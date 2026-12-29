# Explicação — BAdI sem modificar o standard

Roteiro pra replicar o projeto sozinho e entender cada bloco. Âncoras em Python/SQL, porque é de lá que os conceitos vêm.

## 1. O que é um BAdI, em uma frase

É um **hook oficial**: o SAP define uma interface (contrato) e chama sua implementação em pontos específicos do processo standard. Você nunca edita o código do SAP — você preenche o método que ele te oferece.

Equivalência Python: é o padrão de plugin/hook de framework.

```python
# O framework (SAP) define o contrato:
class PurchaseOrderHook(Protocol):
    def process_item(self, item): ...   # chamado a cada item alterado
    def check(self, header, items) -> bool: ...  # chamado no salvar

# Você registra sua implementação; o framework chama.
# Você nunca edita o framework.
```

Diferença pro mundo Python: o registro não é código, é customizing/objeto de repositório — **SE18** mostra a definição (contrato), **SE19** cria sua implementação. E existe a pergunta que não existe em Python: o BAdI é *multiple-use*? Se não for e já houver implementação ativa, a sua não roda "junto" — ativar a sua desliga a outra. Por isso o passo 1 é sempre ler o SE18.

## 2. Por que a regra não mora na classe implementadora

A classe do BAdI (`ZCL_IM_MM_PO_CHECK`) só roda dentro da transação standard. Lógica enterrada nela = lógica intestável sem ME21N, ilegível sem SE19.

Então o desenho separa:

- **`ZCL_MM_PO_CHECK_GUARD`** — a regra, função pura: snapshot + política → achados. Igual a uma função de validação em Python que recebe um dataclass e devolve lista de erros. Testável isolada (16 testes ABAP Unit, sem tabela standard).
- **`ZCL_IM_MM_PO_CHECK`** — adaptador fino: traduz objeto standard → snapshot, chama o guard, traduz achado → mensagem do log. Igual ao handler de framework que só desserializa, chama o serviço e serializa a resposta.
- **`ZMM_PO_BADI_SIMULATE`** — roda o guard sem BAdI, pra exercitar a regra antes da implementação existir. Igual a um script `__main__` de simulação.

Se amanhã a mesma regra precisar rodar num relatório ou numa API, ela já está fora do BAdI. Esse é o teste de desenho: **a regra sobrevive à troca do ponto de entrada.**

## 3. Cada método tem um momento — e um proibido

`ME_PROCESS_PO_CUST` dispara em vários momentos do documento. Usar o método errado é o erro clássico:

- **`PROCESS_ITEM`** — item alterado. Lugar de *default*: propor depósito via `GET_DATA`/`SET_DATA`. Mutação aqui é esperada.
- **`CHECK`** — botão verificar/salvar. Lugar de *validar o documento inteiro* e bloquear com `CH_FAILED`. Mutar aqui é tarde: as checagens do standard já rodaram sobre o dado antigo.
- **`POST`** — documento salvando, número conhecido. Lugar de gravar tabela Z própria, dentro da mesma LUW.
- **Nunca `COMMIT WORK`** em método de BAdI: a transação (LUW) é do standard. Commit seu no meio quebra a atomicidade do documento — equivalente a dar `connection.commit()` dentro de um hook do ORM no meio do `save()` de outro objeto.

## 4. Mensagem de erro não é `MESSAGE TYPE 'E'`

Num relatório, `MESSAGE ... TYPE 'E'` mostra erro e para. Dentro do BAdI, isso quebra a transação Enjoy (ME21N) e o caminho via BAPI — o standard espera as mensagens no **log de mensagens do documento**, pra exibir todas de uma vez, apontando pros campos.

O mecanismo é a macro `mmpur_message_forced` do include `MM_MESSAGES_MAC`:

```abap
INCLUDE mm_messages_mac.
mmpur_message_forced 'E' 'ZMM_PO_CHECK' '002' lv_item_no '' '' ''.
```

Lê-se: tipo, classe de mensagens, número, até 4 variáveis. A classe de mensagens (`ZMM_PO_CHECK`, criada na SE91) é o catálogo de textos — equivalente a um arquivo de mensagens/i18n, não string solta no código. Os textos 001–008 estão no README.

Detalhe de ferramenta: o abaplint não conhece a macro (o include standard não existe fora do SAP), então ela está declarada em `globalMacros` no `abaplint.json`. Sem declarar, o lint acusa erro de parser numa chamada legítima.

## 5. Severidade é decisão de desenho

Achado `E` bloqueia (`CH_FAILED = abap_true`); achado `W` só vai pro log. A pergunta por regra: *"isso torna o documento impossível/errado, ou é um fato que um humano deve ver?"*

- Sem depósito, entrega no passado, preço zero → documento errado → **E**.
- Item duplicado, valor alto sem estratégia de liberação → fato relevante, decisão humana/customizing → **W**.

Bloquear no valor alto, por exemplo, criaria um segundo processo de aprovação competindo com o customizing de release strategy. Enhancement bom expõe; não governa por cima do standard.

## 6. Os três detalhes que os testes provam

1. **Item excluído (`LOEKZ`) é ignorado.** Se o usuário marcou o item pra exclusão, validar o item bloqueia o salvamento que o remove. Em SQL: é o `WHERE loekz IS NULL` que você nunca pode esquecer ao ler itens de documento SAP.
2. **Valor usa `PEINH`.** `NETPR` é preço por `PEINH` unidades: `valor = quantidade * netpr / peinh`. Preço 50 por 10 unidades, quantidade 100 → 500, não 5000. É o erro de unidade clássico — igual confundir preço por caixa com preço por unidade num import.
3. **Categoria isenta não recebe depósito.** Item de serviço (categoria `9`) não tem estoque; exigir depósito dele bloquearia compra de serviço legítima. A lista de isentas é política (dado), não `IF` enterrado.

## 7. Roteiro de replicação

1. Criar `ZCL_MM_PO_CHECK_GUARD` com os tipos (`TY_HEADER`, `TY_ITEM`, `TY_POLICY`, `TY_FINDING`, `TY_RESULT`) — snapshot em tipos Z, nada de tipo standard vazando pra regra.
2. Implementar `DEFAULT_POLICY` e `CHECK` regra a regra, na ordem da tabela do README. Cada regra: condição → `APPEND finding(...)`.
3. Implementar `PROPOSE_STORAGE_LOCATION` com os quatro "não": já tem depósito, item excluído, sem default configurado, categoria isenta.
4. Escrever os testes antes do adaptador: documento limpo, cada regra bloqueando, cada isenção, duplicado avisando sem bloquear, valor com `PEINH`.
5. Criar o relatório de simulação e rodar a regra pela tela de seleção.
6. Só então o adaptador: SE18 (ler definição, multiple-use?), SE91 (mensagens 001–008), SE19 (gerar a classe), colar corpo em `CHECK` e `PROCESS_ITEM`.
7. Testar nos dois caminhos: ME21N e `BAPI_PO_CREATE1`. O BAdI roda nos dois — é por isso que a regra mora nele, e não no relatório do degrau anterior.

## 8. O que este projeto não prova

Nada foi ativado em sistema SAP. Assinaturas e campos seguem a interface publicada e precisam de confirmação no SE18/SE24 do release alvo. Limpeza de mensagens entre chamadas repetidas (`mmpur_context`) e ancoragem no campo (`mmpur_metafield`) estão documentadas no README como próximo passo de ativação — são exatamente as coisas que só transação real revela.
