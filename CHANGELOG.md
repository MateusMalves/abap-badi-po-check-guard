# Changelog

## 0.1.0 — 2026-12-29

- Degrau BAdI/enhancement da trilha SAP ABAP: validação de pedido de compra dentro do standard via BAdI clássico `ME_PROCESS_PO_CUST`, sem modificar objeto standard.
- Regra pura e testável `ZCL_MM_PO_CHECK_GUARD` (snapshot + política → achados com severidade: `E` bloqueia, `W` só vai pro log; item excluído ignorado; valor do documento respeitando `PEINH`), adaptador fino `ZCL_IM_MM_PO_CHECK` (`CHECK` valida com `CH_FAILED` + macros `MM_MESSAGES_MAC`, `PROCESS_ITEM` propõe depósito default via `SET_DATA`, nunca `COMMIT` na LUW do standard) e relatório de simulação `ZMM_PO_BADI_SIMULATE` pra rodar a regra sem BAdI.
- 16 testes ABAP Unit do guard (regras, isenções, severidade, `PEINH`, proposta de depósito).
- abaplint 0 issues local e na CI (macro standard declarada em `globalMacros`); nada ativado/executado em sistema SAP (sem sistema de prática ligado) — assinaturas e campos a confirmar no SE18/SE24, mensagens `ZMM_PO_CHECK` 001–008 documentadas pra criação na SE91.
