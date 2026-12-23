"""Brazilian Portuguese words of the synthetic corpus, with the same names and keys as `lexicon_en`.

A deliverable or system carries its article, because Portuguese needs it: `item` is always written with the article in
front ("a revisão do contrato"), and the sentences are phrased so that no contraction ("da", "na") has to be built.
"""

from lexicon_en import FIRST, LAST, PROJECTS, VENDORS  # noqa: F401  (invented code names and people work in both)

LANGUAGE = "pt-BR"
TEAMS = ["Plataforma de Dados", "Segurança", "Infraestrutura", "Finanças", "IA Aplicada", "Arquitetura Corporativa",
         "Gestão de Fornecedores", "Análise"]
_BASE = {
    "a revisão do contrato": "a renovação do contrato", "a política de retenção": "a tabela de retenção",
    "o relatório de avaliação do modelo": "o plano de avaliação do modelo", "a previsão de custos": "a revisão de custos",
    "a revisão de acessos": "a solicitação de acessos", "o roteiro da plataforma": "o manual da plataforma",
    "a análise do incidente": "a cartilha do incidente", "o registro de decisões": "o registro de reuniões",
    "a auditoria dos dados": "a catalogação dos dados", "o catálogo de serviços": "o contrato de serviços",
    "o plano de capacidade": "o relatório de capacidade", "a lista de exceções": "a política de exceções",
    "o plano de migração": "o relatório de migração", "a biblioteca de prompts": "o índice de prompts",
    "o acerto de licenças": "o inventário de licenças", "o teste de recuperação": "o ensaio de recuperação",
    "o painel de qualidade": "o guia de qualidade", "a avaliação de riscos": "a matriz de riscos",
    "o guia de integração": "o checklist de integração", "o plano de observabilidade": "o manual de observabilidade",
}
QUALIFIERS = [" de Recife", " de Curitiba", " de Manaus", " de Belém"]
LOOKALIKES = {name + q: other + q for q in QUALIFIERS for name, other in _BASE.items()}
DELIVERABLES = list(LOOKALIKES)
_BASE_SYSTEMS = ["o armazém de relatórios", "o repositório de atributos", "o serviço de identidade", "o agendador de lotes",
                 "o índice de documentos", "o razão de faturamento", "o banco de métricas", "o serviço de notificações",
                 "o registro de modelos", "o sistema de chamados", "o barramento de eventos", "o cofre de segredos",
                 "a esteira de compilação", "o arquivo de registros", "o serviço de perfis", "o motor de agendas"]
SYSTEMS = [name + q for q in [" central"] + QUALIFIERS for name in _BASE_SYSTEMS]
UNDISCUSSED = ["a mudança de escritório", "o piloto de computação quântica", "a maratona de programação da empresa",
               "a auditoria de código aberto", "o teste de conexão por satélite", "o bicicletário", "a festa de fim de ano",
               "o programa de estágio no exterior"]

FILLER = {
    "dados": [
        "A qualidade do dado na origem pesa mais do que a ferramenta que a gente coloca em cima.",
        "Cada conjunto de dados precisa de um responsável, senão ninguém percebe quando ele começa a divergir.",
        "As cargas funcionam quase sempre, mas quando falham é difícil descobrir a causa.",
        "Eu queria que os analistas gastassem menos tempo conciliando números e mais tempo usando eles.",
        "Quando um painel discorda de um relatório, a primeira coisa que perguntam é de onde veio o dado.",
        "Um vocabulário comum para cliente e conta evitaria bastante retrabalho.",
        "O acesso tem que ser simples para quem precisa e sem graça para o resto.",
        "Boa parte do armazenamento é cópia que ninguém lembra de ter feito.",
    ],
    "ia": [
        "A pergunta que importa é onde o modelo muda o trabalho e onde ele só muda a demonstração.",
        "Avaliar vem antes de publicar, e com casos parecidos com os nossos.",
        "As pessoas confiam mais num assistente que diz que não sabe do que num que parece sempre certo.",
        "Temos que medir o tempo economizado com honestidade, contando o tempo de conferir.",
        "Mudança de prompt se comporta como mudança de código, então merece revisão.",
        "O risco está menos no modelo e mais no dado que a gente deixa ele ver sem perceber.",
        "Um modelo pequeno que a gente entende costuma valer mais do que um grande alugado.",
        "Latência e custo por chamada decidem mais casos de uso do que a acurácia bruta.",
    ],
    "orcamento": [
        "O gasto é irregular e cai quase todo nas últimas semanas do trimestre.",
        "Prefiro financiar menos coisas direito do que muitas pela metade.",
        "Custo de nuvem é fácil de começar e difícil de atribuir depois.",
        "O financeiro quer uma previsão que dê para defender, não uma previsão otimista.",
        "Renovação merece o mesmo cuidado de uma compra nova, e quase nunca recebe.",
        "A gente devia saber dizer o que pararia de fazer se o envelope diminuísse.",
        "Reserva que todo mundo conhece acaba sendo gasta.",
        "Custo unitário rende uma conversa melhor do que o total.",
    ],
    "gestao": [
        "Os times funcionam melhor quando a fronteira entre eles está clara e a passagem está escrita.",
        "Sempre volto ao pouco tempo que os gestores têm para gerir de verdade.",
        "Incidente ensina mais do que planejamento, desde que a gente escreva enquanto está fresco.",
        "Contratar devagar e integrar bem sempre compensou.",
        "Roteiro é declaração de intenção, e a gente pode mudar quando os fatos mudam.",
        "A dependência entre times é o cronograma real, não importa o que o plano diga.",
        "Padrão ajuda quando tira uma decisão e atrapalha quando acrescenta um formulário.",
        "Fornecedor importante tem que se sentir parte do time, com a mesma expectativa dos dois lados.",
    ],
}
BRIDGES = [
    "Isso tem a ver com o que a gente levantou antes.", "Acho que vale voltar nisso depois.", "Pois é, faz sentido.",
    "Deixa eu pensar em como dizer isso.", "Posso trazer outro ponto de vista?", "É o que eu tenho visto na prática.",
    "Eu tomaria cuidado com essa premissa.", "Boa, vamos em frente.", "Sim, eu cheguei mais ou menos nisso também.",
]
MONTHS = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro",
          "dezembro"]
NOISE_ITEMS = [f"{first} {second}" for first in ["a planilha", "a agenda", "a lista", "o modelo", "o inventário", "a escala",
                                                 "o tutorial", "o roteiro", "a pasta", "o mural"]
               for second in ["de faturas", "de crachás", "de impressoras", "de viagens", "de brindes", "de traduções",
                              "de vagas", "de lanches", "de notebooks", "de placas", "de caixas postais", "de pesquisas",
                              "de salas", "de chaves", "de uniformes", "de malotes", "de ramais", "de boletins"]]
RISKS = [f"{first} {second}" for first in ["Dependência de fornecedor", "Dependência de pessoa-chave", "Perda de dados",
                                           "Falta de licenças", "Saturação da fila", "Expiração de certificado",
                                           "Quebra de esquema", "Queda da região"]
         for second in ["no fluxo de pedidos", "no fluxo de sinistros", "no fluxo de reembolso", "no fluxo de cadastro",
                        "no fluxo de relatórios", "no fluxo de parceiros"]]
INITIATIVES = [f"a política de {first} {second}" for first in ["trabalho remoto", "mesa compartilhada", "papel zero",
                                                               "login único", "liderança rotativa", "porta aberta",
                                                               "semana curta", "caixa zerada"]
               for second in ["no suporte", "na integração", "na revisão", "nas entregas", "no treinamento", "na contratação"]]
ECHO = ["A gente passou rapidamente por {0}; hoje não tem nada para decidir.",
        "{0} apareceu de novo, mais como contexto.",
        "Só lembrando que {0} continua no nosso radar."]

SAY = {
    "budget.proposal": ("Para o orçamento de {a} a proposta é de {amount} mil reais.", "a proposta é de {amount} mil reais"),
    "budget.decision": ("Aprovamos o orçamento de {a} em {amount} mil reais.", "Aprovamos o orçamento de {a}"),
    "budget.amount": ("O orçamento de {a} é de {amount} mil reais.", "{amount} mil reais"),
    "deadline.start": ("{who} vai entregar {item} até {date}.", "{who} vai entregar {item} até {date}"),
    "deadline.move": ("O prazo mudou: {item} fica para {date}.", "{item} fica para {date}"),
    "deadline.hand": ("{who} assume {item} no lugar de {former}, e o prazo agora é {date}.",
                      "{who} assume {item} no lugar de {former}"),
    "deadline.new": ("Então, para {item}, o novo prazo é {date}.", "o novo prazo é {date}"),
    "deadline.twin": ("Já {item} vence em {date}.", "{item} vence em {date}"),
    "blocker.blocks": ("{team} está bloqueando {a} até fechar a verificação interna.", "{team} está bloqueando {a}"),
    "blocker.asks": ("{team} perguntou como está {a}.", "{team} perguntou como está {a}"),
    "rejection.no": ("Decidimos não migrar {system} para {vendor}.", "Decidimos não migrar {system} para {vendor}"),
    "rejection.yes": ("Está aprovado migrar {system} para {vendor}.", "Está aprovado migrar {system} para {vendor}"),
    "workload.item": ("{who} vai cuidar disto: {item}.", "{who} vai cuidar disto: {item}"),
    "workload.other": ("{who} se ofereceu para revisar {item}, mas não vai ser responsável.",
                       "{who} se ofereceu para revisar {item}"),
    "dependency.needs": ("{a} não pode começar antes de terminar {b}.", "{a} não pode começar antes de terminar {b}"),
    "dependency.blocks": ("{team} está segurando {b} por enquanto.", "{team} está segurando {b}"),
    "risk.raised": ("Vamos incluir um risco novo no registro: {risk}.", "incluir um risco novo no registro: {risk}"),
    "risk.mitigated": ("Sobre o risco {risk}: já está mitigado.", "{risk}: já está mitigado"),
    "reopened.done": ("Terminamos {item}, então dá para fechar.", "Terminamos {item}"),
    "reopened.again": ("Vamos ter que reabrir {item}, porque não estava completo.", "Vamos ter que reabrir {item}"),
    "conflict.first": ("{team} informa que {a} está {amount} por cento concluído.", "{a} está {amount} por cento concluído"),
    "conflict.second": ("{team} discorda e coloca {a} em {amount} por cento de conclusão.",
                        "coloca {a} em {amount} por cento de conclusão"),
    "stance.proposes": ("{who} propôs {item}.", "{who} propôs {item}"),
    "stance.opposes": ("{who} foi contra {item}.", "{who} foi contra {item}"),
    "noise.owner": ("Neste mês {who} fica com {item}.", "{who} fica com {item}"),
    "noise.due": ("A ideia é ter {item} até {date}.", "ter {item} até {date}"),
    "noise.done": ("Já concluímos {item}.", "Já concluímos {item}"),
}
ASK = {
    "budget": ["Quanto foi aprovado de orçamento para {a}?", "Com quanto dinheiro {a_short} ficou no fim?",
               "Quanto {a_short} pode gastar?"],
    "budget-chain": ["Quanto foi proposto primeiro para o orçamento de {a}, e quanto foi aprovado no fim?",
                     "{a_short} conseguiu a verba que tinha pedido no começo?"],
    "due-now": ["Qual é o prazo atual e qual era o primeiro prazo para {item}?",
                "Para quando ficou {item}, e para quando era originalmente?"],
    "due-moves": ["Como o prazo mudou, do primeiro ao atual, para {item}?", "Me conta todas as datas que já teve {item}."],
    "owner-now": ["Quem é responsável agora e quem era antes por isto: {item}?",
                  "Com quem está {item} hoje, e quem passou adiante?"],
    "due-latest": ["Qual é a data atual para {item}?", "Até quando a gente precisa ter {item}?"],
    "blocker": ["Qual time está bloqueando {a}?", "Quem está travando {a_short}?"],
    "blocker-asker": ["É o time de {asker} que está bloqueando {a}, ou é outro time?",
                      "{a_short} está parado por causa de {asker} ou de outra equipe?"],
    "rejected": ["Foi aprovado migrar {system} para {vendor}?", "A gente vai mesmo levar {system} para {vendor}?"],
    "workload": ["Quais itens estão sob responsabilidade de {who}?", "Liste tudo o que está na mão de {who}."],
    "dependency": ["De que {a} depende, e qual time está segurando isso?",
                   "Por que {a_short} ainda não começou, e quem poderia destravar?"],
    "risk": ["Qual é a situação atual do risco {risk}?", "Ainda preciso me preocupar com {risk}?"],
    "reopened": ["Já terminamos {item}?", "Posso dar por encerrado {item}?"],
    "conflict": ["Quanto de {a} já foi concluído?", "Em que ponto está {a_short}, e todo mundo concorda?"],
    "stance": ["Quem propôs e quem foi contra {item}?", "Quem defendeu e quem se opôs a isto: {item}?"],
    "unstated-owner": ["Quem é o gerente de {a}?"],
    "unstated-budget": ["Qual é o orçamento aprovado de {a}?"],
    "absence": ["O que foi decidido sobre {topic}?", "Me lembra o que combinamos sobre {topic}."],
}


def spoken_date(date):
    return f"{date.day} de {MONTHS[date.month - 1]}"


def date_keys(date):
    return [spoken_date(date), f"{date.day:02d}/{date.month:02d}", f"{date.day}/{date.month}", date.isoformat()]


def amount_keys(thousands):
    return [f"{thousands} mil", f"{thousands}.000", f"{thousands}k", f"{thousands}000"]


def project_name(name):
    return f"Projeto {name}"


def project_aliases(short):
    return [short, f"o projeto {short}"]


def team_name(name):
    return f"Time de {name}"


def team_aliases(short):
    return [f"o time de {short}"]


BUDGET_THREAD = "Orçamento de {0}"
MIGRATION_THREAD = "Migração: {0} para {1}"
CURRENCY = "BRL"
