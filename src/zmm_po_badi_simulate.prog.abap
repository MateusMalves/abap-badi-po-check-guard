*&---------------------------------------------------------------------*
*& Report ZMM_PO_BADI_SIMULATE
*&---------------------------------------------------------------------*
*& Runs the BAdI rule without the BAdI: builds a purchase order
*& snapshot from the selection screen and shows the findings
*& ZCL_IM_MM_PO_CHECK would emit in ME21N / BAPI_PO_CREATE1.
*& This is how the rule is exercised before anyone creates an
*& SE19 implementation - and how it stays debuggable after.
*& No rule lives here; ZCL_MM_PO_CHECK_GUARD decides.
*&---------------------------------------------------------------------*
REPORT zmm_po_badi_simulate.

SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE TEXT-001.
  PARAMETERS p_pgrp   TYPE string DEFAULT '001'.
  PARAMETERS p_mat    TYPE string DEFAULT 'MAT-1'.
  PARAMETERS p_plant  TYPE string DEFAULT '1000'.
  PARAMETERS p_stor   TYPE string DEFAULT '0001'.
  PARAMETERS p_qty    TYPE p LENGTH 8 DECIMALS 3 DEFAULT 10.
  PARAMETERS p_price  TYPE p LENGTH 8 DECIMALS 2 DEFAULT '100.00'.
  PARAMETERS p_deliv  TYPE d.
SELECTION-SCREEN END OF BLOCK b1.

SELECTION-SCREEN BEGIN OF BLOCK b2 WITH FRAME TITLE TEXT-002.
  " Second item identical to the first: duplicate warning.
  PARAMETERS p_dup    TYPE abap_bool AS CHECKBOX DEFAULT 'X'.
  " Policy limit for the value-without-release warning.
  " 0 switches the rule off, exactly as in the guard.
  PARAMETERS p_maxval TYPE p LENGTH 10 DECIMALS 2 DEFAULT 0.
SELECTION-SCREEN END OF BLOCK b2.

START-OF-SELECTION.
  PERFORM run.

FORM run.
  DATA(ls_header) = VALUE zcl_mm_po_check_guard=>ty_header(
    doc_type = 'NB' vendor = '1000001' purch_group = p_pgrp
    currency = 'BRL' doc_date = sy-datum
    release_strategy = '' ).

  DATA(ls_item) = VALUE zcl_mm_po_check_guard=>ty_item(
    item_no = 10 material = p_mat plant = p_plant
    storage_location = p_stor item_category = ''
    deletion_flag = abap_false
    quantity = p_qty net_price = p_price price_unit = 1
    delivery_date = p_deliv ).

  DATA lt_items TYPE zcl_mm_po_check_guard=>ty_items.
  APPEND ls_item TO lt_items.
  IF p_dup = abap_true.
    ls_item-item_no = 20.
    APPEND ls_item TO lt_items.
  ENDIF.

  DATA(ls_policy) = zcl_mm_po_check_guard=>default_policy( ).
  ls_policy-max_value_without_release = p_maxval.

  DATA(ls_result) = NEW zcl_mm_po_check_guard( )->check(
    is_header = ls_header
    it_items  = lt_items
    is_policy = ls_policy ).

  WRITE: / 'Document value:', ls_result-doc_value,
         / 'Errors:', ls_result-error_count,
           'Warnings:', ls_result-warning_count.
  IF ls_result-has_error = abap_true.
    WRITE: / 'In the BAdI this sets CH_FAILED: save blocked.'.
  ELSE.
    WRITE: / 'In the BAdI the save proceeds; warnings only',
             'land in the message log.'.
  ENDIF.

  IF ls_result-findings IS INITIAL.
    WRITE: / 'No findings.'.
    RETURN.
  ENDIF.

  DATA(lt_copy) = ls_result-findings.
  TRY.
      cl_salv_table=>factory(
        IMPORTING
          r_salv_table = DATA(lo_alv)
        CHANGING
          t_table      = lt_copy ).
      lo_alv->display( ).
    CATCH cx_salv_msg.
      LOOP AT lt_copy INTO DATA(ls_finding).
        WRITE: / ls_finding-severity, ls_finding-rule_id,
                 ls_finding-item_no, ls_finding-message.
      ENDLOOP.
  ENDTRY.
ENDFORM.
