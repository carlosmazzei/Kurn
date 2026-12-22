# Plano de revisão de UI/UX do Kurn

Proposta de 21 de dezembro de 2026, a partir do commit `dc78d44c`. Abrange o app de iPhone e iPad, o controle remoto no Apple Watch e a Live Activity. O objetivo é facilitar o caminho de **gravar → encontrar → consultar ou compartilhar** e preservar a capacidade de ajustar o Kurn para usos recorrentes.

## 1. Ponto de partida

A revisão começa pela versão atual do Kurn. Antes de alterar um fluxo, registrar a versão, o aparelho, as preferências relevantes e o caminho percorrido no app. Conferir no código e nos testes os estados alternativos, os atalhos e as opções de personalização. Comparar o resultado nas mesmas condições.

O [protótipo HTML R10](kurn-interface-review-r10.html) ajuda a entender a intenção inicial. A implementação incorporou escolhas próprias e o produto continuou evoluindo. Por exemplo, o cabeçalho completo preserva o contexto da reunião em todas as abas. Para propor uma mudança, identificar o impacto na tarefa, uma barreira de acessibilidade ou um requisito atual e registrar a evidência nos trilhos U ou OF do [roadmap](../roadmap.md).

Em `8cdfbb13` (#653), a main removeu a geração do artigo por reunião, sua seção em Ajustes, a opção correspondente nas fontes do Ask e a etapa após a transcrição. A aba Conhecimento agora reúne fatos daquela reunião com trechos de origem. A interface passou a usar Conhecimento como nome da função. O leitor da biblioteca reúne fatos, páginas de entidades e suas notas geradas com evidências. Para leitura narrativa de uma reunião, o roteiro usa o Resumo. Para investigar uma afirmação, usa o Conhecimento e segue a evidência até a transcrição ou o áudio.

| Evidência no repositório | O que verificar na prática |
| --- | --- |
| Na [barra de Reuniões](../../Kurn/Views/MeetingsList/MeetingsListToolbar.swift), Conhecimento e Ask abrem como modais, Documentos é empilhado e Biblioteca varia entre iPhone e iPad. | Se as pessoas preveem o destino e conseguem voltar à mesma pasta, busca, posição e seleção. |
| O [gravador](../../Kurn/Views/Recording/RecorderView.swift) tem título editável, ação de descarte com confirmação e limite de Dynamic Type em AX2. | Se é possível editar o título, pausar, salvar e cancelar um descarte com teclado, texto grande, minimização e interrupção de áudio. |
| [Ajustes](../../Kurn/Views/Settings/SettingsView.swift) já agrupa destinos por assunto e exibe o preset atual de transcrição. A função Conhecimento tem uma [tela própria de ajustes](../../Kurn/Views/Settings/KnowledgeSettingsView.swift). | Se uma pessoa encontra a opção pelo efeito desejado e entende o impacto ao mudar modelo, processamento ou escopo. |
| Já existe um [componente de resultado de operação](../../Kurn/Views/Shared/OperationFeedbackView.swift). O trilho OF lista fluxos que ainda têm tratamento próprio, como download de modelos e exportação em lote. | Se cada operação deixa claro o que está em andamento, o que ficou pronto, o que foi preservado e qual ação está disponível. |
| O [histórico de auditoria](README.md#accessibility-audit-history) de novembro registrou problemas residuais no Ask, no player de Áudio, no gravador e no Resumo em AX5. | Repetir com a mesma matriz antes e depois. Verificar na última linha da lista se a barra flutuante cobre a área de toque em AX5. |

As observações acima vêm da leitura do código e dos registros disponíveis. A revisão em aparelho, a contagem atual de toques e o teste com participantes fazem parte da fase inicial.

## 2. Direção de interação e visual

- **Ação principal visível.** Na lista vazia, destacar Gravar. No detalhe, a próxima ação depende do estado da reunião e da aba, como Transcrever quando há áudio pronto. Dar acesso visível às ações essenciais que também aparecem em gestos ou menus.
- **A mesma palavra para a mesma tarefa.** Revisar rótulos do produto, falas do VoiceOver e mensagens nas sete localidades. Usar verbo e objeto quando o contexto for ambíguo, como “Compartilhar resumo” e “Descartar gravação”.
- **Hierarquia pelo conteúdo.** Usar tipografia, espaçamento e alinhamento de `Theme` para guiar a leitura. Reservar a ênfase visual para a ação principal, a seleção e o estado que pede atenção. Consolidar componentes equivalentes conforme as telas forem revisadas.
- **Controles nativos e previsíveis.** Preferir `Button`, `Menu`, `Form`, `ProgressView` e componentes da plataforma. Usar modal para tarefas com começo e fim claros. Prototipar uma navegação persistente para destinos recorrentes se o teste de ida e volta mostrar uma dificuldade real. [Princípios de design da Apple](https://developer.apple.com/design/human-interface-guidelines/design-principles), [barras de abas](https://developer.apple.com/design/human-interface-guidelines/tab-bars), [gestos](https://developer.apple.com/design/human-interface-guidelines/gestures).

### Onde fica cada tipo de personalização

| Alcance | Proposta | Como a pessoa confere o efeito |
| --- | --- | --- |
| Nesta tarefa | Exibir idioma, fonte, filtros ou formato perto da ação que usam. Mostrar filtros ativos e oferecer “Limpar filtros” no estado sem resultados. | Valor selecionado à vista. Mudanças pontuais identificadas como “Nesta reunião”, “Nesta conversa” ou “Nesta exportação”, conforme o caso. |
| Para reutilizar | Usar os presets simples de transcrição, modelos de resumo e pastas inteligentes existentes. Aproximar a opção de salvar da tarefa que a motiva. | Mostrar o nome do preset, modelo ou pasta. Se a pessoa editar um preset, indicar “Personalizado” ao lado do valor atual. |
| Padrão do app | Manter em Ajustes as escolhas persistentes de captura, idioma, transcrição e resumo. Agrupar motor, modelo e parâmetros em “Avançado” dentro da função correspondente. | Explicitar se a escolha afeta os próximos usos. Validar a troca e preservar a configuração anterior quando um download ou confirmação for cancelado. Oferecer restauração por grupo de preferências quando houver um padrão seguro e escopo inequívoco. |
| Privacidade e nuvem | Manter Privacidade e Nuvem fácil de encontrar. Mostrar o destino dos dados e o consentimento exigido junto da ação que usa um provedor externo. | A pessoa sabe onde os dados serão processados e pode cancelar. Um preset ou uma troca de modelo respeita as permissões atuais. |

Validar a descoberta de “Avançado” com uma tarefa concreta, como trocar o motor de transcrição. Seguir as preferências do sistema para aparência, tamanho do texto e movimento. [Ajustes nas diretrizes da Apple](https://developer.apple.com/design/human-interface-guidelines/settings), [acessibilidade nas diretrizes da Apple](https://developer.apple.com/design/human-interface-guidelines/accessibility).

## 3. Backlog por fluxo

**P0** cobre risco de perder conteúdo, ficar bloqueado ou interpretar incorretamente captura, salvamento e envio de dados. **P1** cobre barreiras nas tarefas frequentes. **P2** cobre eficiência avançada e refinamento. A ordem dentro de cada prioridade depende da frequência e das evidências coletadas.

| Prioridade e fluxo | Proposta | Critério de aceitação |
| --- | --- | --- |
| **P0 · Primeira gravação e permissões** | Usar o estado inicial da lista para orientar a primeira gravação. Pedir acesso ao microfone no contexto de Gravar. Após recusa, explicar a consequência e oferecer acesso aos Ajustes do sistema quando aplicável. | A pessoa inicia a captura ou entende como habilitá-la. O gravador deixa claro quando o microfone começou a gravar. |
| **P0 · Gravar, pausar, salvar e recuperar** | Dar destaque a cronômetro, estado, pausa e encerramento. Compactar controles auxiliares em tamanhos grandes preservando o título editável e o acesso a marcador, foto e microfone. Tornar “Salvando”, “Gravação salva” e “Gravação interrompida” reconhecíveis no gravador e na mini barra. | A pessoa distingue pausa, salvamento e interrupção, retorna da mini barra, salva uma única vez por sessão e consegue reabrir o áudio ou chegar à recuperação. |
| **P0 · Apagar e descartar** | Identificar o item e o conteúdo afetado, com verbo específico no botão de confirmação. Usar “Desfazer” onde o domínio já permite a reversão, como vínculos automáticos do Conhecimento. | Cancelar preserva o item. Confirmar mostra o resultado real e mantém foco útil. Ações irreversíveis descrevem a perda antes da confirmação. |
| **P0 · Watch e Live Activity** | Alinhar estados de gravação, pausa e fim com o iPhone. Quando houver atraso ou desconexão, mostrar o último estado confirmado acompanhado da indicação de incerteza. Manter no pulso apenas as ações essenciais da sessão. | Os testes em aparelho cobrem bloqueio, desconexão e reconexão. O temporizador acompanha o estado confirmado e o toque repetido tem um único efeito por ação lógica. |
| **P0 · Trabalho pendente e falha** | Aplicar o padrão de feedback da seção 4 a transcrição, download de modelo, atualização do Conhecimento e exportação em lote, cobrindo retorno à tela e reabertura do app. | Cada teste de falha informa o efeito sobre o conteúdo disponível e oferece o próximo passo real. Resultados parciais identificam os itens afetados. |
| **P1 · Encontrar e organizar** | Dar visibilidade à busca e aos filtros aplicados. Testar a distinção entre lista de reuniões, pasta ativa e destinos globais. Manter ordenação, seleção em lote e pastas inteligentes próximas da lista. Distinguir a biblioteca vazia de uma busca sem correspondências. | Encontrar uma reunião por termo ou filtro, limpar a busca, ordenar por duração e voltar ao mesmo contexto ao sair do detalhe. No iPad, repetir com a barra lateral expandida e recolhida. |
| **P1 · Detalhe, Áudio, Transcrição e Resumo** | Manter o contexto da reunião e a ação principal de cada aba. Levar ações específicas para junto do conteúdo no qual atuam. Dar acesso a tempo de reprodução, timestamps e seções do resumo por controles acessíveis. Tratar PDFs e fotos como conteúdo da reunião e explicitar anexos no compartilhamento. | A pessoa retoma áudio por um trecho da transcrição, localiza uma seção do resumo e confirma os itens que serão exportados. Em AX5, o último controle permanece visível e acionável. |
| **P1 · Ask e Documentos** | Manter fontes, campo de pergunta e estado da resposta visíveis. Recolher passos técnicos da execução. Dar acesso direto à citação e indicar quando um artefato está em prévia, salvo ou atualizado. Explicar o próximo passo quando falta provedor. | A pessoa identifica as fontes autorizadas, chega à evidência de uma resposta, recupera o rascunho após interrupção e encontra o documento salvo. |
| **P1 · Conhecimento** | Priorizar busca, fontes e evidências. Mostrar o escopo da reunião e da biblioteca nos pontos em que a pessoa escolhe onde procurar. Avaliar o agrupamento de Linha do tempo, Comparar, Comunidades e Relações. Nas páginas de entidades, distinguir as notas geradas das afirmações que as sustentam. | Em “Atualizar Conhecimento”, a pessoa entende que está extraindo fatos da transcrição. Durante a atualização, os fatos existentes continuam legíveis. No resultado, diferenciar atualização concluída, nenhum fato novo, falta de pré-requisito e falha recuperável. |
| **P1 · Ajustes e recuperação** | Medir novamente a densidade de Ajustes → Conhecimento após a remoção da seção de artigos. Agrupar opções restantes conforme as dificuldades observadas. Manter ativação, escopo, processamento em nuvem, exportação e exclusão encontráveis. | A pessoa encontra o controle desejado e explica a consequência para as reuniões selecionadas. Na transcrição, encontra o modo avançado e mantém o modelo válido ao cancelar um download. |
| **P2 · Eficiência e acabamento** | Revisar os atalhos já existentes em seleção em lote, filtros salvos e preferências de exportação. Consolidar estilos repetidos em `Theme` e atualizar capturas de divulgação após a estabilização. | O caminho avançado continua encontrável, os fluxos rápidos têm caminho visível e as capturas mostram a versão aprovada. |

Pré-requisitos para decidir escopos maiores, como intervalo de datas personalizado, renomear gravações, complicação no Watch e “Apagados recentemente”, estão no [trilho U do roadmap](../roadmap.md#ui-simplification-and-accessibility-u-track--what-is-left). A revisão de usabilidade pode medir a demanda e registrar evidência para essas decisões.

## 4. Padrão de feedback

Usar `OperationOutcome` e `OperationFeedbackBanner` onde o contrato se aplica. A confirmação da ação aparece junto ao controle, o estado acompanha o conteúdo relevante e um alerta interrompe o fluxo quando a pessoa precisa decidir imediatamente. Usar contagem ou porcentagem quando o trabalho for mensurável. Anunciar mudanças relevantes com VoiceOver uma vez, evitando a leitura de cada atualização de progresso. [Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback), [indicadores de progresso](https://developer.apple.com/design/human-interface-guidelines/progress-indicators), [alertas](https://developer.apple.com/design/human-interface-guidelines/alerts).

| Estado | O que comunicar | Exemplo para validar |
| --- | --- | --- |
| Em andamento | Etapa atual e progresso real quando disponível. Mostrar cancelamento ou possibilidade de sair apenas quando o fluxo suportar. | “Transcrevendo a gravação” ou “Exportando 2 de 5 reuniões”. |
| Concluído | Resultado e caminho para abri-lo se ele estiver em outro lugar. Confirmações breves servem para ações que dispensam recuperação. | “Gravação salva” com acesso à reunião ao final da captura. |
| Sem alterações | Distinguir uma verificação que confirmou o estado atual de uma extração sem novos fatos. | “Nenhum fato novo encontrado.” |
| Parcial | Quantos itens concluíram e quais precisam de atenção. | “3 de 5 reuniões exportadas” com “Ver 2 falhas” e possibilidade de repetir só os itens elegíveis. |
| Falhou ou foi interrompido | Efeito sobre o item, motivo conhecido e próxima ação. Manter a mensagem acessível enquanto exigir uma decisão. | “A transcrição foi interrompida. O áudio está salvo.” com “Tentar novamente” quando houver suporte. |
| Bloqueado | Pré-requisito e atalho para resolvê-lo, quando existir. | “Permita o acesso ao microfone para gravar” com “Abrir Ajustes” após recusa da permissão. |
| Cancelado | Efeito do cancelamento quando houver dúvida sobre arquivos, trabalho parcial ou preferências. | “Download cancelado. Seu modelo atual continua ativo.” |

Revisar o foco ao abrir e fechar modais, após erro de validação e ao apresentar um resultado solicitado. Em capturas e exportações, confirmar o resultado com o estado persistido. Se a pessoa voltar à tela depois, o estado deve refletir o que efetivamente existe.

## 5. Validação

### Roteiro de tarefas

Entregar a tarefa em linguagem natural, sem citar botões. Usar o mesmo conjunto de reuniões de teste no antes e no depois, com dados fictícios e, nos fluxos de nuvem, um provedor controlado.

| Cenário | Resultado observável |
| --- | --- |
| “Registre esta reunião, pause, volte a gravar e depois encontre o áudio.” | Captura salva, aberta e reproduzida. Repetir com microfone negado, minimização, bloqueio e interrupção. |
| “Encontre a reunião sobre orçamento, entre nela e volte para sua busca.” | Reunião certa aberta, termo e filtros preservados. Repetir com lista longa, nenhum resultado e ordenação por duração. |
| “Descubra o que foi decidido e ouça o trecho que fundamenta a decisão.” | Resumo consultado e trecho encontrado na transcrição ou evidência do Conhecimento. |
| “Investigue onde o projeto foi mencionado e atualize o Conhecimento desta reunião.” | A pessoa distingue a aba da reunião do leitor global, abre a evidência e explica o resultado da extração. Repetir com a função desativada, sem pré-requisito de extração e com falha após uma atualização anterior bem-sucedida. |
| “Envie só o resumo. Depois compartilhe várias reuniões de uma vez.” | Prévia e seleção corretas, confirmação do resultado e compreensão da falha parcial simulada. |
| “Pergunte sobre uma reunião e confira de onde veio a resposta.” | Fontes selecionadas, citação aberta e documento salvo quando solicitado. Repetir sem provedor e com resposta interrompida. |
| “Mude o padrão para futuras transcrições e desista de instalar outro modelo.” | A pessoa encontra a configuração, explica seu alcance e mantém o valor válido após cancelar. |
| “Pare a gravação pelo relógio e confirme onde o áudio ficou.” | Relógio e iPhone refletem a sessão finalizada e o áudio é encontrado. Repetir com reconexão. |

### Método e critérios de saída

1. **Coletar a linha de base.** Fazer percursos independentes por dois revisores com as heurísticas de Nielsen. Observar pessoas novas e recorrentes em duas rodadas curtas com 5 a 8 participantes por rodada, incluindo quem usa tecnologia assistiva. Complementar com uma semana de uso interno em aparelho e feedback voluntário do TestFlight. Registrar sucesso sem ajuda, primeiro toque, tempo total, tempo ativo, toques, telas, retrocessos e uma resposta curta sobre o que aconteceu após salvar, falhar ou enviar. [Heurísticas de Nielsen](https://www.nngroup.com/articles/ten-usability-heuristics/), [método de avaliação heurística](https://www.nngroup.com/articles/how-to-conduct-a-heuristic-evaluation/).
2. **Priorizar pela evidência.** Para cada achado, registrar tarefa, estado, aparelho, versão, idioma, passos, evidência e impacto. Usar a escala 1 para detalhe visual, 2 para atrito recuperável, 3 para bloqueio sem caminho óbvio e 4 para risco de perda, privacidade ou inacessibilidade de uma tarefa crítica. Abrir um item executável com correção proposta e critério de aceite por achado confirmado.
3. **Cobrir acessibilidade e adaptação.** Em iPhone e iPad, verificar modo claro e escuro, tamanho padrão, AX3 e AX5, rotação e largura compacta no iPad. Rodar os fluxos críticos com VoiceOver + Cortina de Tela e Controle por Voz, e verificar navegação por teclado no iPad. No Watch, testar VoiceOver, maior texto e diferenciação sem cor. Cobrir Reduzir Movimento, Reduzir Transparência, Aumentar Contraste, Formas de Botões, Inversão Inteligente e Diferenciar sem Cor nas telas do trilho U. Mirar 44 × 44 pt no iPhone e iPad. Adotar 4,5:1 para texto comum, 3:1 para texto grande e 3:1 para componentes visuais relevantes como referência de contraste WCAG 2.2 AA. Rótulo, ícone ou forma complementam a cor nas mudanças de estado. [Acessibilidade da Apple](https://developer.apple.com/design/human-interface-guidelines/accessibility), [WCAG 2.2](https://www.w3.org/TR/WCAG22/).
4. **Aproveitar testes existentes.** Rodar [AccessibilityAuditUITests](../../KurnUITests/AccessibilityAuditUITests.swift) e os [testes de fluxo](../../KurnUITests/Flows/). Usar [AccessibilityBaselineUITests](../../KurnUITests/AccessibilityBaselineUITests.swift) para comparar os mesmos estados e tamanhos medidos. Fechar as lacunas de regressão com cenários determinísticos para retomada de contexto, falha com nova tentativa, resultado parcial, cancelamento de download e controles no fim de listas em AX5. Usar os [testes de captura](../../KurnUITests/ScreenshotUITests.swift) e os [do Watch](../../KurnWatchUITests/ScreenshotUITests.swift) como ponto de partida para as comparações visuais. Registrar a validação em aparelho no [checklist físico](../release-physical-checklist.md).
5. **Aprovar por evidência.** Na rodada final, a meta proposta é que pelo menos 80% dos participantes concluam cada tarefa principal sem ajuda. Mostrar a contagem bruta ao lado do percentual. Na primeira rodada, confirmar o percurso de Gravar → Salvar e escolher um gargalo medido para remover ao menos um toque ou uma troca de tela. Toda etapa adicionada aos fluxos principais deve ter benefício demonstrado no teste. Cada cenário P0 deve passar no dispositivo alvo, sem achados de severidade 3 ou 4 abertos no escopo da entrega. Verificar em aparelho que todas as pessoas da rodada que concluírem os cenários de gravação e recuperação conseguem dizer se o áudio foi salvo e onde encontrá-lo. Registrar versão, resultado e captura autorizada quando houver.

### Registro reutilizável

| Tarefa e estado inicial | Aparelho, build, idioma e acessibilidade | Antes | Depois | Severidade e evidência | Decisão |
| --- | --- | --- | --- | --- | --- |
| Gravar, pausar e encontrar o áudio | A registrar | Sucesso, toques, telas, tempo e impedimentos | Mesmas métricas | Link para teste ou observação | Manter, iterar ou reverter |

## 6. Sequência de entrega

| Etapa | Trabalho | Saída esperada |
| --- | --- | --- |
| **A · Medir** | Rodar os percursos atuais e a matriz inicial, com foco em gravação, busca, resumo e recuperação. | Inventário de estados e problemas reproduzíveis com evidência e severidade, ligado aos itens U e OF. |
| **B · Proteger o fluxo principal** | Implementar correções P0 em PRs pequenos por fluxo. Validar estados de captura, acessibilidade dos controles, feedback e versão física no Watch e na Live Activity. | Tarefas críticas passam e as mensagens correspondem ao resultado persistido. |
| **C · Prototipar e simplificar** | Comparar a navegação atual com uma variante para Biblioteca, Conhecimento, Ask e Documentos. Avaliar o agrupamento de opções em Ajustes → Conhecimento e o caminho para transcrição avançada. Comparar descoberta, retorno ao contexto e acesso às opções. | Documentar a decisão, atualizar o roadmap e implementar as propostas aprovadas em PRs por fluxo. Quando um protótipo ajudar a comparar alternativas, [arquivar a revisão](README.md#adding-a-revision) com o escopo avaliado. |
| **D · Validar e publicar** | Repetir as tarefas com participantes, executar regressão automatizada e o checklist físico. Revisar traduções e gravar as capturas finais para a versão. | Comparação antes/depois, pendências registradas no roadmap e evidências nas notas da entrega. |

Acessibilidade, linguagem e comportamento de erro entram nos critérios de cada PR. Se uma hipótese de navegação ou disposição falhar no teste, reverter a mudança daquele fluxo e manter as correções independentes já validadas.
