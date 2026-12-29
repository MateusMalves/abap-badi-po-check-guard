*&---------------------------------------------------------------------*
*& Class ZCL_IM_MM_PO_CHECK
*&---------------------------------------------------------------------*
*& Implementing class of the classic BAdI ME_PROCESS_PO_CUST
*& (interface IF_EX_ME_PROCESS_PO_CUST).
*&
*& This is the adapter, and it is deliberately thin: translate
*& the standard objects into the guard's snapshot, call the
*& guard, translate findings back into the MM message log.
*& No rule lives here - rules live in ZCL_MM_PO_CHECK_GUARD,
*& where ABAP Unit reaches them without ME21N.
*&
*& How this class comes to exist in a real system (SE19):
*&   1. SE18: read the BAdI definition first - interface,
*&      methods, and whether it is multiple-use. If an active
*&      implementation already exists and the BAdI is not
*&      multiple-use, the new rule is composed into that
*&      implementation; activating a second one would switch
*&      the first off.
*&   2. SE19: create the implementation; SAP generates this
*&      class with every interface method as an empty stub.
*&      Only CHECK and PROCESS_ITEM get a body here - the
*&      generated stubs for the other methods stay empty.
*&      That is why this file shows two methods, not all of
*&      them: it is the part a human writes.
*&   3. SE91: create message class ZMM_PO_CHECK with messages
*&      001-008 (texts in README.md) before activating.
*&
*& Contract rules this adapter obeys:
*&   - Never modify standard objects. The BAdI is the sanctioned
*&     extension point; that is the whole point of it.
*&   - Never COMMIT WORK / ROLLBACK WORK in a BAdI method. The
*&     purchase order LUW belongs to the standard; POST is the
*&     method for writing own Z tables inside that same LUW.
*&   - CHECK validates, it does not mutate. Defaulting a field
*&     is PROCESS_ITEM's job (SET_DATA); doing it in CHECK is
*&     too late and confuses the standard's own checks.
*&   - Messages go through the MM_MESSAGES_MAC macros so they
*&     land in the PO message log pointing at the field. A
*&     plain MESSAGE ... TYPE 'E' breaks the Enjoy transaction
*&     and the BAPI path - and this BAdI also runs when the
*&     order is created via BAPI_PO_CREATE1, not only ME21N.
*&   - Blocking is CH_FAILED = abap_true plus an 'E' message.
*&     Warnings are emitted as 'W' and never set CH_FAILED.
*&
*& Not activated in any SAP system - see README.md. Method
*& signatures come from the interface; confirm them in SE18
*& on the target release before pasting into a generated class.
*&---------------------------------------------------------------------*
CLASS zcl_im_mm_po_check DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES if_ex_me_process_po_cust.

  PRIVATE SECTION.
    METHODS policy
      RETURNING
        VALUE(rs_policy) TYPE zcl_mm_po_check_guard=>ty_policy.

    METHODS snapshot_item
      IMPORTING
        is_data        TYPE mepoitem
      RETURNING
        VALUE(rs_item) TYPE zcl_mm_po_check_guard=>ty_item.
ENDCLASS.


CLASS zcl_im_mm_po_check IMPLEMENTATION.

  METHOD if_ex_me_process_po_cust~check.
    INCLUDE mm_messages_mac.

    DATA(ls_header_data) = im_header->get_data( ).
    DATA(ls_header) = VALUE zcl_mm_po_check_guard=>ty_header(
      doc_type         = ls_header_data-bsart
      vendor           = ls_header_data-lifnr
      purch_group      = ls_header_data-ekgrp
      currency         = ls_header_data-waers
      doc_date         = ls_header_data-bedat
      release_strategy = ls_header_data-frgsx ).

    DATA lt_items TYPE zcl_mm_po_check_guard=>ty_items.
    LOOP AT im_header->get_items( ) INTO DATA(ls_item_ref).
      APPEND snapshot_item( ls_item_ref-item->get_data( ) )
        TO lt_items.
    ENDLOOP.

    DATA(ls_result) = NEW zcl_mm_po_check_guard( )->check(
      is_header = ls_header
      it_items  = lt_items
      is_policy = policy( ) ).

    LOOP AT ls_result-findings INTO DATA(ls_finding).
      DATA(lv_item_no) = |{ ls_finding-item_no }|.
      DATA(lv_msgno) = SWITCH string( ls_finding-rule_id
        WHEN 'HDR_PUR_GROUP'        THEN '001'
        WHEN 'ITEM_STORAGE'         THEN '002'
        WHEN 'ITEM_DELIVERY_MISSING' THEN '003'
        WHEN 'ITEM_DELIVERY_PAST'   THEN '004'
        WHEN 'ITEM_QTY'             THEN '005'
        WHEN 'ITEM_PRICE'           THEN '006'
        WHEN 'ITEM_DUPLICATE'       THEN '007'
        WHEN 'DOC_VALUE_NO_RELEASE' THEN '008'
        ELSE '001' ).
      " Unknown rule ids fall back to 001: surfaced, never
      " swallowed.
      mmpur_message_forced ls_finding-severity
        'ZMM_PO_CHECK' lv_msgno lv_item_no '' '' ''.
    ENDLOOP.

    IF ls_result-has_error = abap_true.
      ch_failed = abap_true.
      im_header->invalidate( ).
    ENDIF.
  ENDMETHOD.

  METHOD if_ex_me_process_po_cust~process_item.
    DATA ls_data TYPE mepoitem.
    ls_data = im_item->get_data( ).
    DATA(lo_guard) = NEW zcl_mm_po_check_guard( ).
    DATA(lv_proposed) = lo_guard->propose_storage_location(
      is_item   = snapshot_item( ls_data )
      is_policy = policy( ) ).
    IF lv_proposed IS NOT INITIAL.
      ls_data-lgort = lv_proposed.
      im_item->set_data( ls_data ).
    ENDIF.
  ENDMETHOD.

  METHOD policy.
    rs_policy = zcl_mm_po_check_guard=>default_policy( ).
    " Company policy would be read here (own Z table or
    " customizing), never hardcoded into the guard. The
    " defaults keep the sample honest: no storage location
    " is proposed until a default is configured.
  ENDMETHOD.

  METHOD snapshot_item.
    rs_item = VALUE #(
      item_no          = is_data-ebelp
      material         = is_data-matnr
      plant            = is_data-werks
      storage_location = is_data-lgort
      item_category    = is_data-pstyp
      deletion_flag    = xsdbool( is_data-loekz IS NOT INITIAL )
      quantity         = is_data-menge
      net_price        = is_data-netpr
      price_unit       = is_data-peinh
      delivery_date    = is_data-eeind ).
  ENDMETHOD.

ENDCLASS.
