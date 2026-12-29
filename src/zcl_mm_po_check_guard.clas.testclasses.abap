*&---------------------------------------------------------------------*
*& ABAP Unit tests for ZCL_MM_PO_CHECK_GUARD.
*& The point of the split: every BAdI rule is proven here, with
*& no ME21N, no SE19 implementation and no standard table.
*& Not executed in this environment (no SAP system) - see README.
*&---------------------------------------------------------------------*
CLASS ltcl_po_check_guard DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS clean_document_has_no_findings FOR TESTING.
    METHODS missing_purch_group_blocks FOR TESTING.
    METHODS purch_group_optional_by_policy FOR TESTING.
    METHODS missing_storage_blocks FOR TESTING.
    METHODS exempt_category_skips_storage FOR TESTING.
    METHODS deleted_item_is_skipped FOR TESTING.
    METHODS delivery_date_missing_blocks FOR TESTING.
    METHODS delivery_date_in_past_blocks FOR TESTING.
    METHODS zero_quantity_blocks FOR TESTING.
    METHODS zero_price_blocks FOR TESTING.
    METHODS zero_price_allowed_by_policy FOR TESTING.
    METHODS duplicate_item_warns_not_blocks FOR TESTING.
    METHODS high_value_without_release_warns FOR TESTING.
    METHODS high_value_with_release_is_clean FOR TESTING.
    METHODS doc_value_uses_price_unit FOR TESTING.
    METHODS propose_storage_location_rules FOR TESTING.

    METHODS header
      RETURNING
        VALUE(rs_header) TYPE zcl_mm_po_check_guard=>ty_header.
    METHODS item
      RETURNING
        VALUE(rs_item) TYPE zcl_mm_po_check_guard=>ty_item.
    METHODS run
      IMPORTING
        is_header        TYPE zcl_mm_po_check_guard=>ty_header
        it_items         TYPE zcl_mm_po_check_guard=>ty_items
        is_policy        TYPE zcl_mm_po_check_guard=>ty_policy
      RETURNING
        VALUE(rs_result) TYPE zcl_mm_po_check_guard=>ty_result.
    METHODS has_rule
      IMPORTING
        is_result     TYPE zcl_mm_po_check_guard=>ty_result
        iv_rule_id    TYPE string
      RETURNING
        VALUE(rv_found) TYPE abap_bool.
ENDCLASS.


CLASS ltcl_po_check_guard IMPLEMENTATION.

  METHOD header.
    rs_header = VALUE #(
      doc_type = 'NB' vendor = '1000001' purch_group = '001'
      currency = 'BRL' doc_date = '20261229'
      release_strategy = '' ).
  ENDMETHOD.

  METHOD item.
    rs_item = VALUE #(
      item_no = 10 material = 'MAT-1' plant = '1000'
      storage_location = '0001' item_category = ''
      deletion_flag = abap_false
      quantity = 10 net_price = '100.00' price_unit = 1
      delivery_date = '20270115' ).
  ENDMETHOD.

  METHOD run.
    rs_result = NEW zcl_mm_po_check_guard( )->check(
      is_header = is_header
      it_items  = it_items
      is_policy = is_policy ).
  ENDMETHOD.

  METHOD has_rule.
    READ TABLE is_result-findings TRANSPORTING NO FIELDS
      WITH KEY rule_id = iv_rule_id.
    rv_found = xsdbool( sy-subrc = 0 ).
  ENDMETHOD.

  METHOD clean_document_has_no_findings.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( item( ) ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_false( ls-has_error ).
    cl_abap_unit_assert=>assert_initial( ls-findings ).
  ENDMETHOD.

  METHOD missing_purch_group_blocks.
    DATA(ls_header) = header( ).
    ls_header-purch_group = ''.
    DATA(ls) = run(
      is_header = ls_header
      it_items  = VALUE #( ( item( ) ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_true( ls-has_error ).
    cl_abap_unit_assert=>assert_true(
      has_rule( is_result = ls iv_rule_id = 'HDR_PUR_GROUP' ) ).
  ENDMETHOD.

  METHOD purch_group_optional_by_policy.
    DATA(ls_header) = header( ).
    ls_header-purch_group = ''.
    DATA(ls_policy) = zcl_mm_po_check_guard=>default_policy( ).
    ls_policy-require_purch_group = abap_false.
    DATA(ls) = run(
      is_header = ls_header
      it_items  = VALUE #( ( item( ) ) )
      is_policy = ls_policy ).
    cl_abap_unit_assert=>assert_false( ls-has_error ).
  ENDMETHOD.

  METHOD missing_storage_blocks.
    DATA(ls_item) = item( ).
    ls_item-storage_location = ''.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_true( ls-has_error ).
    cl_abap_unit_assert=>assert_true(
      has_rule( is_result = ls iv_rule_id = 'ITEM_STORAGE' ) ).
  ENDMETHOD.

  METHOD exempt_category_skips_storage.
    " Service item ('9'): no stock, no storage location.
    DATA(ls_item) = item( ).
    ls_item-storage_location = ''.
    ls_item-item_category = '9'.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_false( ls-has_error ).
  ENDMETHOD.

  METHOD deleted_item_is_skipped.
    " Everything wrong, but the item is being deleted: the
    " save that removes it must not be blocked by it.
    DATA(ls_item) = item( ).
    ls_item-deletion_flag = abap_true.
    ls_item-storage_location = ''.
    ls_item-quantity = 0.
    ls_item-net_price = 0.
    ls_item-delivery_date = ''.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_false( ls-has_error ).
    cl_abap_unit_assert=>assert_initial( ls-findings ).
  ENDMETHOD.

  METHOD delivery_date_missing_blocks.
    DATA(ls_item) = item( ).
    ls_item-delivery_date = ''.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( is_result = ls
                iv_rule_id = 'ITEM_DELIVERY_MISSING' ) ).
  ENDMETHOD.

  METHOD delivery_date_in_past_blocks.
    DATA(ls_item) = item( ).
    ls_item-delivery_date = '20261201'.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( is_result = ls
                iv_rule_id = 'ITEM_DELIVERY_PAST' ) ).
  ENDMETHOD.

  METHOD zero_quantity_blocks.
    DATA(ls_item) = item( ).
    ls_item-quantity = 0.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( is_result = ls iv_rule_id = 'ITEM_QTY' ) ).
  ENDMETHOD.

  METHOD zero_price_blocks.
    DATA(ls_item) = item( ).
    ls_item-net_price = 0.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( is_result = ls iv_rule_id = 'ITEM_PRICE' ) ).
  ENDMETHOD.

  METHOD zero_price_allowed_by_policy.
    DATA(ls_item) = item( ).
    ls_item-net_price = 0.
    DATA(ls_policy) = zcl_mm_po_check_guard=>default_policy( ).
    ls_policy-allow_zero_price = abap_true.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = ls_policy ).
    cl_abap_unit_assert=>assert_false( ls-has_error ).
  ENDMETHOD.

  METHOD duplicate_item_warns_not_blocks.
    DATA(ls_second) = item( ).
    ls_second-item_no = 20.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( item( ) ) ( ls_second ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_false( ls-has_error ).
    cl_abap_unit_assert=>assert_equals(
      act = ls-warning_count exp = 1 ).
    cl_abap_unit_assert=>assert_true(
      has_rule( is_result = ls iv_rule_id = 'ITEM_DUPLICATE' ) ).
  ENDMETHOD.

  METHOD high_value_without_release_warns.
    DATA(ls_policy) = zcl_mm_po_check_guard=>default_policy( ).
    ls_policy-max_value_without_release = '500.00'.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( item( ) ) )
      is_policy = ls_policy ).
    " 10 x 100.00 = 1000.00 > 500.00, no release strategy.
    cl_abap_unit_assert=>assert_false( ls-has_error ).
    cl_abap_unit_assert=>assert_true(
      has_rule( is_result = ls
                iv_rule_id = 'DOC_VALUE_NO_RELEASE' ) ).
  ENDMETHOD.

  METHOD high_value_with_release_is_clean.
    DATA(ls_header) = header( ).
    ls_header-release_strategy = 'FR'.
    DATA(ls_policy) = zcl_mm_po_check_guard=>default_policy( ).
    ls_policy-max_value_without_release = '500.00'.
    DATA(ls) = run(
      is_header = ls_header
      it_items  = VALUE #( ( item( ) ) )
      is_policy = ls_policy ).
    cl_abap_unit_assert=>assert_initial( ls-findings ).
  ENDMETHOD.

  METHOD doc_value_uses_price_unit.
    " NETPR 50.00 per 10 units, quantity 100 -> 500.00,
    " not 5000.00. PEINH is not decoration.
    DATA(ls_item) = item( ).
    ls_item-quantity = 100.
    ls_item-net_price = '50.00'.
    ls_item-price_unit = 10.
    DATA(ls) = run(
      is_header = header( )
      it_items  = VALUE #( ( ls_item ) )
      is_policy = zcl_mm_po_check_guard=>default_policy( ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls-doc_value exp = '500.00' ).
  ENDMETHOD.

  METHOD propose_storage_location_rules.
    DATA(lo_guard) = NEW zcl_mm_po_check_guard( ).
    DATA(ls_policy) = zcl_mm_po_check_guard=>default_policy( ).
    ls_policy-default_storage_location = '0002'.

    DATA(ls_item) = item( ).
    ls_item-storage_location = ''.
    cl_abap_unit_assert=>assert_equals(
      act = lo_guard->propose_storage_location(
              is_item = ls_item is_policy = ls_policy )
      exp = '0002' ).

    " Never overwrite what the user typed.
    ls_item-storage_location = '0009'.
    cl_abap_unit_assert=>assert_initial(
      lo_guard->propose_storage_location(
        is_item = ls_item is_policy = ls_policy ) ).

    " Exempt category: propose nothing.
    ls_item-storage_location = ''.
    ls_item-item_category = '9'.
    cl_abap_unit_assert=>assert_initial(
      lo_guard->propose_storage_location(
        is_item = ls_item is_policy = ls_policy ) ).

    " No default configured: propose nothing.
    ls_item-item_category = ''.
    ls_policy-default_storage_location = ''.
    cl_abap_unit_assert=>assert_initial(
      lo_guard->propose_storage_location(
        is_item = ls_item is_policy = ls_policy ) ).
  ENDMETHOD.

ENDCLASS.
