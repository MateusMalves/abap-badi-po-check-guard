*&---------------------------------------------------------------------*
*& Class ZCL_MM_PO_CHECK_GUARD
*&---------------------------------------------------------------------*
*& The rule behind the BAdI, with no BAdI in it.
*&
*& A BAdI implementation is the worst place to keep logic: it only
*& runs inside the standard transaction, it is hard to test, and
*& the next developer reads it through SE19. So the rule lives
*& here, as a pure function over a snapshot of the purchase order
*& (header + items in Z types), and the implementing class
*& ZCL_IM_MM_PO_CHECK only translates: standard objects -> snapshot
*& -> findings -> MM message log. Same split as a Python service
*& behind a framework hook: the hook is thin, the rule is testable
*& without booting the framework.
*&
*& Findings carry a severity on purpose. 'E' blocks the save
*& (CH_FAILED in the BAdI CHECK method); 'W' only lands in the
*& message log. Deciding which rules block and which ones warn
*& is the design decision of an enhancement - blocking on a
*& governance hint (document value without release strategy)
*& would fight the standard release customizing instead of
*& surfacing the fact.
*&
*& Policy is data, not constants buried in IFs: what is required,
*& which item categories are exempt and where the value limit
*& sits can change per company without touching the rule.
*&---------------------------------------------------------------------*
CLASS zcl_mm_po_check_guard DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    CONSTANTS co_severity_error   TYPE c LENGTH 1 VALUE 'E'.
    CONSTANTS co_severity_warning TYPE c LENGTH 1 VALUE 'W'.

    TYPES: BEGIN OF ty_header,
             doc_type         TYPE string,
             vendor           TYPE string,
             purch_group      TYPE string,
             currency         TYPE string,
             doc_date         TYPE d,
             release_strategy TYPE string,
           END OF ty_header.

    TYPES: BEGIN OF ty_item,
             item_no          TYPE i,
             material         TYPE string,
             plant            TYPE string,
             storage_location TYPE string,
             item_category    TYPE c LENGTH 1,
             deletion_flag    TYPE abap_bool,
             quantity         TYPE p LENGTH 8 DECIMALS 3,
             net_price        TYPE p LENGTH 8 DECIMALS 2,
             price_unit       TYPE i,
             delivery_date    TYPE d,
           END OF ty_item.
    TYPES ty_items TYPE STANDARD TABLE OF ty_item WITH EMPTY KEY.

    TYPES: BEGIN OF ty_policy,
             require_purch_group       TYPE abap_bool,
             require_storage_location  TYPE abap_bool,
             default_storage_location  TYPE string,
             exempt_item_categories    TYPE string,
             allow_zero_price          TYPE abap_bool,
             max_value_without_release TYPE p LENGTH 10 DECIMALS 2,
           END OF ty_policy.

    TYPES: BEGIN OF ty_finding,
             severity TYPE c LENGTH 1,
             rule_id  TYPE string,
             item_no  TYPE i,
             message  TYPE string,
           END OF ty_finding.
    TYPES ty_findings TYPE STANDARD TABLE OF ty_finding
      WITH EMPTY KEY.

    TYPES: BEGIN OF ty_result,
             findings      TYPE ty_findings,
             has_error     TYPE abap_bool,
             error_count   TYPE i,
             warning_count TYPE i,
             doc_value     TYPE p LENGTH 10 DECIMALS 2,
           END OF ty_result.

    CLASS-METHODS default_policy
      RETURNING
        VALUE(rs_policy) TYPE ty_policy.

    METHODS check
      IMPORTING
        is_header       TYPE ty_header
        it_items        TYPE ty_items
        is_policy       TYPE ty_policy
      RETURNING
        VALUE(rs_result) TYPE ty_result.

    "! Storage location the BAdI may propose in PROCESS_ITEM,
    "! or initial when it must not touch the item. Proposing a
    "! default is a mutation, so it belongs to PROCESS_ITEM;
    "! CHECK only validates and never changes data.
    METHODS propose_storage_location
      IMPORTING
        is_item          TYPE ty_item
        is_policy        TYPE ty_policy
      RETURNING
        VALUE(rv_storage) TYPE string.

  PRIVATE SECTION.
    TYPES: BEGIN OF ty_seen_key,
             material         TYPE string,
             plant            TYPE string,
             storage_location TYPE string,
           END OF ty_seen_key.
    TYPES ty_seen_keys TYPE STANDARD TABLE OF ty_seen_key
      WITH EMPTY KEY.

    METHODS is_exempt
      IMPORTING
        iv_category    TYPE c
        is_policy      TYPE ty_policy
      RETURNING
        VALUE(rv_exempt) TYPE abap_bool.

    METHODS finding
      IMPORTING
        iv_severity     TYPE c
        iv_rule_id      TYPE string
        iv_item_no      TYPE i DEFAULT 0
        iv_message      TYPE string
      RETURNING
        VALUE(rs_finding) TYPE ty_finding.
ENDCLASS.


CLASS zcl_mm_po_check_guard IMPLEMENTATION.

  METHOD default_policy.
    rs_policy = VALUE #(
      require_purch_group       = abap_true
      require_storage_location  = abap_true
      default_storage_location  = ''
      " '9' = service item: no stock, no storage location.
      exempt_item_categories    = '9'
      allow_zero_price          = abap_false
      max_value_without_release = 0 ).
  ENDMETHOD.

  METHOD check.
    IF is_policy-require_purch_group = abap_true
       AND is_header-purch_group IS INITIAL.
      APPEND finding(
        iv_severity = co_severity_error
        iv_rule_id  = 'HDR_PUR_GROUP'
        iv_message  = 'Purchasing group is required' )
        TO rs_result-findings.
    ENDIF.

    DATA lt_seen TYPE ty_seen_keys.

    LOOP AT it_items INTO DATA(ls_item).
      " Items flagged for deletion are leaving the document.
      " Validating them would block the very save that removes
      " them - the classic BAdI self-own.
      IF ls_item-deletion_flag = abap_true.
        CONTINUE.
      ENDIF.

      IF is_policy-require_storage_location = abap_true
         AND ls_item-storage_location IS INITIAL
         AND is_exempt( iv_category = ls_item-item_category
                        is_policy   = is_policy ) = abap_false.
        APPEND finding(
          iv_severity = co_severity_error
          iv_rule_id  = 'ITEM_STORAGE'
          iv_item_no  = ls_item-item_no
          iv_message  = |Item { ls_item-item_no }: |
                     && 'storage location is required' )
          TO rs_result-findings.
      ENDIF.

      IF ls_item-delivery_date IS INITIAL.
        APPEND finding(
          iv_severity = co_severity_error
          iv_rule_id  = 'ITEM_DELIVERY_MISSING'
          iv_item_no  = ls_item-item_no
          iv_message  = |Item { ls_item-item_no }: |
                     && 'delivery date is required' )
          TO rs_result-findings.
      ELSEIF is_header-doc_date IS NOT INITIAL
             AND ls_item-delivery_date < is_header-doc_date.
        APPEND finding(
          iv_severity = co_severity_error
          iv_rule_id  = 'ITEM_DELIVERY_PAST'
          iv_item_no  = ls_item-item_no
          iv_message  = |Item { ls_item-item_no }: |
                     && 'delivery date is before document date' )
          TO rs_result-findings.
      ENDIF.

      IF ls_item-quantity <= 0.
        APPEND finding(
          iv_severity = co_severity_error
          iv_rule_id  = 'ITEM_QTY'
          iv_item_no  = ls_item-item_no
          iv_message  = |Item { ls_item-item_no }: |
                     && 'quantity must be positive' )
          TO rs_result-findings.
      ENDIF.

      IF ls_item-net_price <= 0
         AND is_policy-allow_zero_price = abap_false.
        APPEND finding(
          iv_severity = co_severity_error
          iv_rule_id  = 'ITEM_PRICE'
          iv_item_no  = ls_item-item_no
          iv_message  = |Item { ls_item-item_no }: |
                     && 'net price must be positive' )
          TO rs_result-findings.
      ENDIF.

      " NETPR is the price for PEINH units, not per unit.
      " Ignoring the price unit overstates the document value
      " by exactly that factor.
      DATA(lv_price_unit) = COND i(
        WHEN ls_item-price_unit > 0 THEN ls_item-price_unit
        ELSE 1 ).
      rs_result-doc_value = rs_result-doc_value
        + ls_item-quantity * ls_item-net_price / lv_price_unit.

      IF ls_item-material IS NOT INITIAL.
        DATA(ls_key) = VALUE ty_seen_key(
          material         = ls_item-material
          plant            = ls_item-plant
          storage_location = ls_item-storage_location ).
        READ TABLE lt_seen TRANSPORTING NO FIELDS
          WITH KEY material         = ls_key-material
                   plant            = ls_key-plant
                   storage_location = ls_key-storage_location.
        IF sy-subrc = 0.
          APPEND finding(
            iv_severity = co_severity_warning
            iv_rule_id  = 'ITEM_DUPLICATE'
            iv_item_no  = ls_item-item_no
            iv_message  = |Item { ls_item-item_no }: same |
                       && 'material/plant/storage as an '
                       && 'earlier item - consider merging' )
            TO rs_result-findings.
        ELSE.
          APPEND ls_key TO lt_seen.
        ENDIF.
      ENDIF.
    ENDLOOP.

    " Warning, not error: approval governance belongs to the
    " release strategy customizing. The BAdI surfaces the fact;
    " it does not invent a second approval process.
    IF is_policy-max_value_without_release > 0
       AND rs_result-doc_value
           > is_policy-max_value_without_release
       AND is_header-release_strategy IS INITIAL.
      APPEND finding(
        iv_severity = co_severity_warning
        iv_rule_id  = 'DOC_VALUE_NO_RELEASE'
        iv_message  = 'Document value above policy limit '
                   && 'without a release strategy' )
        TO rs_result-findings.
    ENDIF.

    LOOP AT rs_result-findings INTO DATA(ls_finding).
      IF ls_finding-severity = co_severity_error.
        rs_result-has_error = abap_true.
        rs_result-error_count = rs_result-error_count + 1.
      ELSE.
        rs_result-warning_count = rs_result-warning_count + 1.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD propose_storage_location.
    IF is_item-storage_location IS NOT INITIAL
       OR is_item-deletion_flag = abap_true
       OR is_policy-default_storage_location IS INITIAL
       OR is_exempt( iv_category = is_item-item_category
                     is_policy   = is_policy ) = abap_true.
      RETURN.
    ENDIF.
    rv_storage = is_policy-default_storage_location.
  ENDMETHOD.

  METHOD is_exempt.
    rv_exempt = xsdbool(
      iv_category IS NOT INITIAL
      AND is_policy-exempt_item_categories CA iv_category ).
  ENDMETHOD.

  METHOD finding.
    rs_finding = VALUE #(
      severity = iv_severity
      rule_id  = iv_rule_id
      item_no  = iv_item_no
      message  = iv_message ).
  ENDMETHOD.

ENDCLASS.
