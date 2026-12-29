# ABAP BAdI — Purchase Order Check Guard (MM)

Regra de validação de pedido de compra **dentro do standard**, pelo ponto de extensão sancionado: implementação do BAdI clássico **`ME_PROCESS_PO_CUST`** (interface `IF_EX_ME_PROCESS_PO_CUST`), sem tocar em objeto standard. O desenho é o ponto do projeto: a regra mora numa classe pura testável (`ZCL_MM_PO_CHECK_GUARD`), e a classe implementadora (`ZCL_IM_MM_PO_CHECK`) é só o adaptador fino entre os objetos do standard e a regra.

Projeto da trilha SAP ABAP — degrau **BAdI/enhancement**, depois da base clássica, CDS, upload e BAPI. SAP em formação, engenharia sênior: a bagagem de quem já escreveu hook/plugin em Python (regra testável fora do framework, adaptador fino na borda) aplicada ao vocabulário ABAP, sem se vender como experiente em SAP.

## A pergunta que ele responde

> Como barrar um pedido de compra inválido no salvamento — na ME21N **e** via `BAPI_PO_CREATE1` — sem modificar o standard e sem enterrar a regra onde nenhum teste alcança?

## Onde cada método entra (e o que ele nunca faz)

| Método do BAdI | Papel neste projeto | Nunca |
|---|---|---|
| `PROCESS_ITEM` | Propor depósito (`LGORT`) default quando a política configura um e o item está sem — mutação via `GET_DATA`/`SET_DATA`, no momento certo | Sobrescrever o que o usuário digitou; propor pra categoria isenta (serviço) |
| `CHECK` | Validar o documento inteiro (cabeçalho + itens) e bloquear com `CH_FAILED = abap_true` + mensagem `E` no log de mensagens do pedido | Mutar dado (tarde demais), `COMMIT WORK` (a LUW é do standard), `MESSAGE ... TYPE 'E'` puro (quebra a transação Enjoy e o caminho BAPI) |
| `POST` | Não usado — seria o lugar de gravar tabela Z própria dentro da mesma LUW | — |
| Demais métodos | Stubs vazios gerados pelo SE19; só se implementa o que se usa | — |

Mensagens vão pelas macros de `MM_MESSAGES_MAC` (`mmpur_message_forced`), pra caírem no log de mensagens do pedido apontando pro campo — é o mecanismo que a classe de exemplo do standard (`CL_EXM_IM_ME_PROCESS_PO_CUST`) usa.

## As regras (política é dado, não IF enterrado)

`ZCL_MM_PO_CHECK_GUARD=>CHECK` recebe snapshot do documento + política e devolve achados com severidade. **`E` bloqueia o salvamento; `W` só vai pro log** — decidir o que bloqueia e o que avisa é a decisão de desenho de um enhancement.

| Regra | Severidade | Por quê |
|---|---|---|
| `HDR_PUR_GROUP` — grupo de compras vazio | E | Sem grupo, ninguém é dono do pedido |
| `ITEM_STORAGE` — item sem depósito (categoria isenta fora, ex.: serviço `9`) | E | Estoque sem endereço vira divergência de inventário |
| `ITEM_DELIVERY_MISSING` / `ITEM_DELIVERY_PAST` — entrega vazia ou antes da data do documento | E | Data impossível contamina MRP e relatório |
| `ITEM_QTY` / `ITEM_PRICE` — quantidade/preço ≤ 0 (preço zero liberável por política) | E | Documento estruturalmente impossível |
| `ITEM_DUPLICATE` — mesmo material/centro/depósito em dois itens | W | Provavelmente era um item só; quem decide é o comprador |
| `DOC_VALUE_NO_RELEASE` — valor acima do limite da política sem estratégia de liberação | W | Governança de aprovação é do customizing de release; o BAdI expõe o fato, não inventa um segundo processo de aprovação |

Detalhes que separam regra de estudo de regra que encosta em sistema:

- **Item marcado pra exclusão (`LOEKZ`) é ignorado.** Validar item que está saindo bloqueia justamente o salvamento que o remove — o auto-gol clássico de BAdI.
- **Valor do documento respeita `PEINH`** (unidade de preço): `NETPR` é preço por `PEINH` unidades, não por unidade. Ignorar isso superestima o valor exatamente por esse fator.
- **Política como estrutura** (`TY_POLICY`): o que é obrigatório, categorias isentas, depósito default e limite de valor mudam por empresa sem tocar na regra. No adaptador, a política viria de tabela Z/customizing — nunca hardcoded no guard.

## Camadas

| Objeto | Papel |
|---|---|
| `ZCL_MM_PO_CHECK_GUARD` | A regra inteira, pura: snapshot + política → achados com severidade, valor do documento, proposta de depósito. Zero chamada ao standard |
| `ZCL_IM_MM_PO_CHECK` | Adaptador: `GET_DATA`/`GET_ITEMS` → snapshot → guard → macros de mensagem + `CH_FAILED`. Só `CHECK` e `PROCESS_ITEM` têm corpo |
| `ZMM_PO_BADI_SIMULATE` | Roda a regra sem o BAdI: monta o snapshot da tela de seleção e mostra os achados em ALV. É como a regra se exercita antes de existir implementação SE19 — e como continua depurável depois |

## Como isso nasce num sistema real (documentado, não executado)

1. **SE18 primeiro**: ler a definição do BAdI — interface, métodos e se é *multiple-use*. Se já existe implementação ativa e o BAdI não é multiple-use, a regra nova se compõe na implementação existente; ativar uma segunda desliga a primeira.
2. **SE19**: criar a implementação; o SAP gera `ZCL_IM_MM_PO_CHECK` com todos os métodos da interface como stubs. Só `CHECK` e `PROCESS_ITEM` ganham corpo (é por isso que o arquivo mostra dois métodos, não todos: é a parte que um humano escreve).
3. **SE91**: criar a classe de mensagens `ZMM_PO_CHECK` antes de ativar:
   - `001` Purchasing group is required
   - `002` Item &: storage location is required
   - `003` Item &: delivery date is required
   - `004` Item &: delivery date is before document date
   - `005` Item &: quantity must be positive
   - `006` Item &: net price must be positive
   - `007` Item &: same material/plant/storage as an earlier item
   - `008` Document value above policy limit without a release strategy
4. Testar na ME21N **e** via BAPI — o BAdI roda nos dois caminhos, e é exatamente por isso que a regra mora nele e não num relatório.

## Estrutura

```
src/
  zcl_mm_po_check_guard.clas.abap              " a regra, pura e testável
  zcl_mm_po_check_guard.clas.testclasses.abap  " 16 testes ABAP Unit
  zcl_im_mm_po_check.clas.abap                 " adaptador BAdI (CHECK + PROCESS_ITEM)
  zmm_po_badi_simulate.prog.abap               " simulação sem BAdI + ALV
EXPLICACAO.md                                  " conceito a conceito, SQL/Python
CHANGELOG.md
abaplint.json                                  " lint estático (macro do standard declarada)
.github/workflows/abaplint.yml                  " CI: abaplint a cada push/PR
```

Nomes de arquivo no padrão abapGit, prontos para importar num sistema de prática.

## Validação — e o limite dela, dito plainamente

- Lint estático com [abaplint](https://abaplint.org): **0 issues** (local e na CI), sintaxe ABAP 7.54. A macro `mmpur_message_forced` (definida no include standard `MM_MESSAGES_MAC`, que não existe neste ambiente) está declarada em `globalMacros` no `abaplint.json` — sem isso o parser não conhece a chamada.
- **Nada foi ativado nem executado num sistema SAP** (produtivo nem de prática): não há sistema ligado neste ambiente. CI verde aqui significa ABAP bem-formado e parseável, **não** BAdI disparando na ME21N. Os 16 testes ABAP Unit também não rodaram.
- Assinaturas dos métodos vêm da interface `IF_EX_ME_PROCESS_PO_CUST` e os campos de `MEPOHEADER`/`MEPOITEM` (`BSART`, `EKGRP`, `FRGSX`, `LGORT`, `PSTYP`, `LOEKZ`, `PEINH`, `EEIND`…) seguem a interface publicada do BAdI — **confirmar no SE18/SE24 do release alvo** antes de colar na classe gerada pelo SE19.
- Com um sistema de prática: importar via abapGit, criar mensagens (SE91), criar a implementação (SE19), ativar, testar ME21N + BAPI e rodar os testes.

## Limitações conhecidas

- **Sem leitura de política real**: `POLICY( )` no adaptador devolve o default; tabela Z/customizing de política é o passo seguinte num sistema real, declarado em vez de simulado.
- **Sem `mmpur_metafield`/`mmpur_business_obj`**: a mensagem aponta pro item pelo número no texto, não ancora no campo da tela. Ancorar no campo exige os metafields do standard (`MMMFD`) confirmados em sistema — fora do que dá pra provar sem um.
- **Limpeza de mensagens próprias em chamadas repetidas** (`mmpur_context`/`mmpur_remove_msg_by_context`) não está implementada: `PROCESS_ITEM`/`CHECK` disparam a cada alteração, e num sistema real é preciso remover os achados da chamada anterior antes de emitir os novos, senão o log acumula duplicata. Documentado aqui porque é o próximo passo óbvio na ativação — e o tipo de coisa que só aparece testando em transação real.
- Um tipo de documento, sem conta contábil, sem schedule line: escopo declarado, não esquecimento.

> Honestidade de escopo: projeto de estudo da trilha SAP ABAP, de quem está estudando SAP ABAP/CDS/RAP (em formação, ainda sem trabalho em SAP) com experiência prévia longa em backend Python, banco de dados e DevOps/Cloud. Não executado em sistema SAP produtivo nem de prática.
