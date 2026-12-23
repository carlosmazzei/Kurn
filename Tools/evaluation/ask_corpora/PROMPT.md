# Prompt: corpus de reuniões longas escrito por outro LLM

Cole tudo abaixo da linha em um LLM que não seja o Claude, de preferência em um modo com arquivos, Python e navegação.
Uma conversa por série dá resultado melhor do que pedir tudo de uma vez.

---

Você vai escrever um conjunto de dados público para avaliar um aplicativo que transcreve reuniões e responde perguntas
sobre elas. O texto precisa parecer uma transcrição real e, ao mesmo tempo, ter um gabarito exato. **Tudo é inventado.**

## O que entregar

- **6 séries** (3 em português do Brasil, 3 em inglês), cada uma em um arquivo `.txt` UTF-8 no formato descrito abaixo.
- **4 reuniões por série**, da mesma equipe ou grupo, com 3 a 6 semanas entre elas.
- **75 a 105 minutos por reunião**: entre **11.000 e 15.500 palavras faladas cada**, sem contar nomes de quem fala.
- **30 a 40 perguntas por série**, com gabarito.
- Um **resumo de referência** por reunião.
- Um arquivo `FONTES.md` com o que você consultou (veja "Referências externas").

Assuntos, um por série, bem diferentes entre si:

1. pt-BR: equipe de produto e tecnologia de uma empresa média troca de fornecedor de pagamentos
2. pt-BR: hospital pequeno reorganiza o pronto atendimento
3. pt-BR: produtora planeja e grava um documentário
4. en: a manufacturer recalls a kitchen appliance and redesigns a part
5. en: a university lab runs a field study with a delayed permit
6. en: a finance and operations team closes the year and changes its budget process

Nomes de arquivo: `pt-pagamentos.txt`, `pt-pronto-atendimento.txt`, `pt-documentario.txt`, `en-appliance-recall.txt`,
`en-field-study.txt`, `en-budget-close.txt`.

## Trabalhe nesta ordem, uma série por vez

1. **Roteiro.** Antes de qualquer fala: 5 a 9 participantes com jeito de falar próprio, pauta de cada reunião, 25 a 35 fatos
   com a reunião em que são ditos, o que muda de uma reunião para outra e uma lista do que **nunca** é dito.
2. **Transcrição em blocos** de cerca de 2.000 palavras. Escreva todos os blocos até o fim. Não resuma, não pule trechos,
   não use "[continua]" nem reticências no lugar de conversa. Se atingir o limite da resposta, pare no fim de uma fala,
   escreva `CONTINUAR` e siga do ponto exato quando eu responder.
3. **Fatos, armadilhas e perguntas**, escritos olhando para a transcrição pronta.
4. **Conferência** com a lista do fim.

## Onde a reunião acontece

- Decida no roteiro se cada série é **presencial**, **virtual** ou **híbrida**, e varie entre as séries: pelo menos duas virtuais e uma
  híbrida.
- Nos primeiros dois minutos de cada reunião, a própria conversa deixa isso claro, sem ninguém anunciar ("põe o celular no meio da
  mesa", "seu microfone tá fechado", "quem tá na sala me ouve?").
- Tudo o que vem depois combina com isso. Quem está em casa não oferece bolo nem puxa cadeira; quem está na sala não "cai" nem
  compartilha a tela. Na híbrida, fica claro quem está onde.

## Como as pessoas falam

- Falas de tamanhos variados: muitas de 1 a 8 palavras, várias de 20 a 60, algumas explicações de 100 a 200.
- Hesitação, autocorreção ("em março, não, abril"), frase abandonada, interrupção, gente voltando a um ponto já encerrado.
- Assuntos paralelos com começo, meio e fim, com seus próprios números, datas e responsáveis. Eles ocupam a maior parte da
  reunião e nenhuma pergunta depende deles. São o que torna difícil achar a informação certa.
- Os fatos do gabarito ficam **espalhados** do começo ao fim, com pelo menos um depois de 80% da reunião.
- Um mesmo assunto volta em momentos diferentes da reunião, com outras palavras.
- Números e datas por extenso, como na fala ("quarenta e dois mil", "dia quinze de maio").
- De 5 a 10 erros típicos de transcrição automática por reunião: palavra trocada por outra de som parecido, nome próprio com
  grafia errada, pontuação estranha. Nunca dentro de uma fala que serve de evidência.
- A fala que serve de evidência soa como as outras. Nada de "fica oficialmente aprovada a proposta de..." com o nome completo
  do assunto: a pessoa diz "tá, então vamos com o totem", e quem leu a conversa entende.
- Nem toda fala é animada ou elogia a anterior, e nada em CAIXA ALTA para dar ênfase.
- Nada de frases que se repetem entre reuniões, nem abertura e encerramento iguais. Ninguém fala em tópicos, ninguém resume
  tudo de forma perfeita, ninguém diz "conforme discutido".

## O que precisa existir em cada série

- um prazo que muda pelo menos uma vez e um valor que muda duas vezes
- um responsável trocado por outro
- uma proposta com alguém a favor e alguém contra, decidida só numa reunião posterior
- uma proposta rejeitada e uma adiada
- algo dado como concluído e depois reaberto
- algo que bloqueia outra coisa, e um inocente que parece ser o bloqueio
- dois números que duas pessoas defendem e que ninguém resolve
- dois nomes parecidos (pessoas, projetos ou sistemas) que não são a mesma coisa
- um assunto combinado de ser discutido e que nunca é
- um atributo natural de perguntar e que nunca é dito (salário, custo, data)

## Formato do arquivo

Seções começam com `[nome]`. Células são separadas por `|`, listas por `;`. Não use `|` nem linhas em branco dentro de falas.

```
[language]
pt-BR
[summary]
One English sentence about the series.
[entities]
telhado | project | Obra do telhado | o telhado
andaime | team | Equipe do andaime | o pessoal do andaime
moacir | person | Moacir Lins | Moacir
[meeting m1 | 2026-02-03T19:30:00 | internalMeeting]
Célia: Boa noite, gente. Vamos começar.
#telmoacir Moacir: Eu fico responsável pela obra do telhado e peço mais dois orçamentos.
#teldata1 Moacir: A obra termina no dia trinta de março, se não chover.
[facts]
teldono | telhado | assignedTo | moacir | agreed/commitment | telmoacir | Eu fico responsável pela obra do telhado | Moacir
teld1 | telhado | dueOn | date:2026-03-30 | agreed/internalDecision | teldata1 | dia trinta de março | trinta de março; 30 de março; 30/03; 2026-03-30
[traps]
[questions]
quem | fact | teldono | | | auto | Quem cuida da obra do telhado?
[followups]
f-quando | teld1 | | | auto | Quem cuida da obra do telhado? | O Moacir. | E ele prometeu para quando?
[reference m1]
O Moacir assumiu a obra do telhado, com término em 30 de março.
```

**`[entities]`**: `chave | tipo | nome | apelidos`. Tipos: `topic project initiative person team organization system technology
decisionThread actionItem risk question metric`. O nome de toda `organization` começa com `Example `, e a fala usa o apelido.

**`[meeting id | início | contexto]`**: ids `m1` a `m4`; contexto `internalMeeting`, `vendorDiscussion`, `workshop` ou
`executiveConversation`. Cada linha é `Pessoa: fala`. A linha que serve de evidência começa com `#rotulo `, só letras minúsculas
e números, único no arquivo inteiro. Os horários são calculados depois: não escreva minutagem.

**`[facts]`**: `chave | sujeito | predicado | alvo | modalidade/tipo | rótulo | citação | formas da resposta`

- A **citação** é um trecho copiado letra por letra da fala rotulada, e sozinha sustenta o fato.
- O **alvo** é a chave de uma entidade, ou `number:42000 BRL`, `date:2026-05-04`, `enum:approved`.
- Um `!` antes do predicado nega o fato.
- Modalidades: `reported proposed agreed disputed hypothetical observed`.
- Tipos: `internalDecision internalProposal internalStatusReport internalHypothesis commitment vendorClaim researchFinding
  analystForecast externalObservation question`.
- **Formas da resposta** são as maneiras de escrever o valor em uma resposta certa. Uma pergunta de duas pessoas em que se
  possam trocar os papéis não deve ter formas.

| Predicado | Sujeito | Alvo |
| --- | --- | --- |
| `assignedTo` | actionItem, risk, question, project, initiative, decisionThread | person, team ou organization |
| `owns` | person, team ou organization | entidade |
| `dueOn` | actionItem, project, initiative, risk, question, decisionThread, metric | `date:` com dia |
| `hasStatus` | qualquer | `enum:` da lista abaixo |
| `reportsMetric` | qualquer | `number:valor unidade` |
| `resolves` | qualquer | question, risk, decisionThread ou actionItem |
| `proposes` `approves` `rejects` `supports` `opposes` `challenges` `dependsOn` `blocks` `partOf` `supersedes` | qualquer | entidade |

Status: `proposed approved rejected deferred superseded revoked committed inProgress completed cancelled reopened identified
mitigated accepted closed open blocked revised ready`.

**`[traps]`**: `chave | sujeito | predicado | alvo | rótulo | citação | motivo | formas da resposta`: o que uma resposta apressada diria
e está errado, como o prazo antigo. São sempre 8 colunas, e o que a linha afirma tem de ser falso ou ter deixado de valer: "o Mateus
apoiou" não é armadilha para "quem propôs?", mas "o Mateus propôs" é.

**`[questions]`**: `id | tipo | fatos esperados | armadilhas | outros rótulos que podem ser citados | marcas | pergunta`

- Tipos, todos presentes: `fact temporal contrast list relation conflict attribution absence document`.
- `absence`: fatos esperados vazios. O assunto aparece na conversa, mas a resposta não.
- `document`: pede uma ata, um relatório ou um comunicado, com pelo menos 3 fatos que não podem faltar. 2 por série.
- Marca `auto`: as formas da resposta bastam para dar a nota. Exige formas em todos os fatos e armadilhas da pergunta. Nunca em
  `list` nem em `document`.
- Marca `paraphrase`: **metade das perguntas**. Usa palavras que não aparecem na fala da evidência, como alguém que não lembra
  os termos usados. Não basta trocar uma palavra.
- Outras marcas: `multiHop budgetChanged deadlineMoved ownerChanged statusChanged reopened whoSaid aggregation unstatedAttribute`.

**`[followups]`**: `id | fatos esperados | armadilhas | outros rótulos | marcas | pergunta anterior | resposta anterior | pergunta`. Só faz sentido
depois da anterior, e a resposta anterior não entrega a nova. 4 por série.

**`[reference m1]`** a **`[reference m4]`**: resumo de 150 a 300 palavras do que uma pessoa ausente precisa saber: decisões, pendências com
responsável e prazo, riscos e o que ficou sem resposta. Só o que foi dito naquela reunião.

## Referências externas

Se você navega na internet, procure no Hugging Face e em repositórios acadêmicos conjuntos de reuniões reais ou de fala
espontânea, principalmente em português do Brasil. Use-os **só para estudar o ritmo da fala**: duração dos turnos, interrupções,
mudanças de assunto.

- Não copie frases, nomes, números nem histórias de nenhum conjunto. O corpus precisa poder ser publicado sem restrição.
- Em `FONTES.md`, liste em tabela: nome, link, licença **lida na página do conjunto**, idioma, quantidade e duração das reuniões, se tem
  perguntas e respostas, e se serviria para teste direto. Se não conseguir abrir a página ou achar a licença, escreva isso.
  Não preencha de memória.
- Dê destaque a conjuntos com **perguntas e respostas sobre reuniões** e a qualquer um em português.

## Regras

- Nenhuma pessoa, empresa, marca, produto ou caso real, nem de passagem (transportadora, loja, aplicativo, banco, universidade). Nenhum dado pessoal que pareça verdadeiro (telefone, documento, endereço, e-mail).
- O diálogo paralelo não pode contradizer um fato, responder a uma pergunta com outro valor, nem responder a uma pergunta `absence`.

## Conferência antes de entregar

Se você executa Python, confira por código. Se não, confira lendo, e diga que foi assim.

1. Cada reunião tem de 11.000 a 15.500 palavras faladas. Informe a contagem de cada uma.
2. Toda citação existe letra por letra na fala do seu rótulo, e todo rótulo é único.
3. Toda chave usada em fatos, armadilhas e perguntas existe.
4. Todo predicado, status, tipo e modalidade está nas listas acima, com o sujeito e o alvo permitidos.
5. Nenhuma forma de resposta de uma armadilha é igual ou está contida em uma forma de um fato da mesma pergunta, nem o contrário.
6. Nenhuma fala de mais de 8 palavras se repete na série.
7. Para cada pergunta `absence`, releia as 4 reuniões: a resposta não está em lugar nenhum.
8. Nada contradiz o lugar da reunião (presencial, virtual ou híbrida).
9. Para cada valor, prazo ou responsável do gabarito, nenhuma outra fala diz algo diferente sem que isso esteja previsto como mudança.

Entregue os arquivos, a contagem de palavras por reunião e a lista do que não conseguiu cumprir. Não esconda falhas: um
gabarito errado é pior do que um arquivo incompleto.
