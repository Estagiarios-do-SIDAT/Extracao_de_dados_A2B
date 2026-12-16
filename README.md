# Extração de dados — A2B

**CONTRATO n° 34/2020 SEGEDAM** — Prestação de serviços gerenciados de proteção de dados.
- Contratada: PROTECT4 SERVIÇOS EM TECNOLOGIA DA INFORMAÇÃO LTDA., CNPJ 06.266.214/0001-90.
- Pregão Eletrônico 56/2020; processo 015.059/2020-0.
- Vigência de 25/11/2020 a 24/11/2025, com vigência máxima até 24/11/2026.
- Unidade fiscalizadora: Setid.
- Registro público: <https://contas.tcu.gov.br/contrata2/web/externo/consultaPublicaTermoContratual.xhtml?code=15942>.
- Painel: **histórico congelado** de 1 ano e 1 mês, encerramentos de 24/11/2025 a 23/12/2026 (inclusive), em horário de Brasília: 13 ciclos completos. Pertencimento pela abertura original: aberto até 24/11/2026 é da A2B; aberto a partir de 25/11/2026 é da Protect4. O último ciclo recebe os chamados do contrato antigo encerrados no mês seguinte ao fim do contrato.
- Ciclo de exibição: dia 24 a dia 23 do mês seguinte (24/11 a 23/12, 24/12 a 23/01, ...), confirmado em 2026-12-14 ([powerbi-query.md, seção 5](powerbi/powerbi-query.md#5-período-da-consulta)).

> Até 2026-12-10 este painel se chamava **Protect4**. Desde 2026-12-11 ele é identificado como **A2B**. O nome **Protect4** passou a designar o painel do novo contrato (**CONTRATO n° 44/2026 SEGEDAM**), que tem repositório próprio: `Extracao_de_dados_Protect4`. Os dois contratos são da mesma pessoa jurídica e usam o mesmo grupo do SDM (`Fornecedores - A2B`), mas são painéis, ciclos e regras distintos.

Repositório com consultas SQL, documentações e planilhas de validação usadas para apurar os indicadores **FAIA** e **FARC** da **A2B** a partir da base do **CA Service Desk Manager**.

O objetivo do projeto é manter, em um só lugar, as consultas usadas na apuração dos indicadores, a explicação das regras aplicadas e os arquivos de conferência contra os relatórios recebidos.

Este repositório atende **somente a A2B**. COI e Decision têm repositórios próprios (`Extracao_de_dados_COI` e `Extracao_de_dados_Decision`) e nada deles vive aqui. A antiga pasta `Queries`, onde os três núcleos conviviam, **não é mais fonte operacional** — desde 2026-09-18 a fonte oficial da A2B é este repositório.

## Estrutura do repositório

```text
.
├── queries/
│   ├── consulta_faia_a2b_protect4.sql      referência técnica do FAIA
│   ├── consulta_farc_a2b_protect4.sql      referência técnica do FARC
│   └── consulta_faia_farc_painel.sql       referência do painel: FAIA e FARC juntos, histórico congelado (fonte do .m)
├── powerbi/
│   ├── consulta_faia_farc_power_bi.m       A consulta do painel (Power Query M, única): calendário FeriadosTCU + SQL
│   ├── FeriadosTCU.m                       calendário de feriados (cópia da consulta FeriadosTCU do PBIX)
│   ├── powerbi-query.md                    documentação do painel: período, manutenção, colunas, feriados
│   └── documentacao-powerbi-a2b.html       leitura dentro do painel (visual HTML Content)
├── docs/
│   ├── faia-calculation.md                 como o FAIA é calculado
│   ├── farc-calculation.md                 como o FARC é calculado
│   └── historico/                          texto substituído (SharePoint) e o feriados.txt antigo
├── analysis/
│   └── planilhas de comparação
├── project-context/
│   └── A2B-HISTORICO-CONTEXTO-MESTRE.md    Histórico Mestre da A2B
├── support/
│   ├── consulta_logs_chamados_listados.sql
│   ├── consulta_status_chamados.sql
│   ├── consulta_status_hold.sql
│   └── consulta_tipos_chamado.sql
├── README.md
└── .git/
```

## O que é FAIA

O **FAIA** mede o prazo de **primeiro atendimento**.

A consulta identifica quando o chamado passou para o fornecedor e quando ocorreu o primeiro andamento do atendimento. Depois compara esse tempo com a meta definida para a severidade do chamado.

Quando o tempo passa da meta, a consulta calcula:

- tempo excedido;
- `nHR_FAIA`;
- valor final do FAIA.

## O que é FARC

O **FARC** mede o prazo de **atendimento/resolução**.

A consulta calcula o tempo considerado válido para o atendimento do chamado e compara esse total com a meta aplicável. Quando há extrapolação, calcula:

- tempo excedido;
- `nHR_FARC`;
- valor final do FARC.

Quais status contam e quais pausam a contagem, inclusive o registro da solução (`SOLN`) que muda o status sem gravar `ST`, está em [cálculo do FARC](docs/farc-calculation.md), seção 5.

## Consultas principais

A A2B tem dois grupos de arquivos, com finalidades diferentes.

**`queries/` — consultas individuais.** São as **referências técnicas** de cada indicador. É onde a regra de cálculo mora e é o que se consulta quando há dúvida sobre um número.

| Arquivo | Finalidade |
|---|---|
| `queries/consulta_faia_a2b_protect4.sql` | Calcula o FAIA da A2B |
| `queries/consulta_farc_a2b_protect4.sql` | Calcula o FARC da A2B |

**Consulta do painel.** Reúne os dois indicadores para consumo pelo Power BI.

| Arquivo | Finalidade |
|---|---|
| `powerbi/consulta_faia_farc_power_bi.m` | **a consulta do Power BI** (a única; colada no Editor Avançado): lê o calendário da consulta `FeriadosTCU` do PBIX e executa o SQL abaixo |
| `queries/consulta_faia_farc_painel.sql` | consulta de referência do painel: FAIA e FARC juntos. Fonte do `.m` (gerado por `tools/gerar_powerbi_m.ps1`) e usada em testes; não se cola no Power BI |

O `.m` lê o calendário da consulta `FeriadosTCU` do mesmo PBIX (Consulta Nula, não carregada) e o envia ao SQL no parâmetro `@Feriados`. Não há arquivo, SharePoint nem credencial de calendário. O painel nunca teve atualização incremental: cada atualização carrega a janela congelada inteira.

Ela:

- reúne FAIA e FARC do mesmo chamado na **mesma linha**;
- retorna **uma linha por chamado**;
- **não repete** as colunas compartilhadas do chamado;
- mantém as colunas específicas de cada indicador;
- foi estruturada para consumo pelo Power BI (um único resultado, sem `GO`, sem diagnósticos, tipos nativos);
- usa `nHR_FAIA` e `nHR_FARC` **proporcionais e decimais**;
- cobre o **histórico congelado** de encerramentos de 24/11/2025 a 23/12/2026, com abertura original de 24/11/2025 a 24/11/2026 (pertencimento ao contrato); eventos até 24/11/2026 para os encerrados antes do fim do contrato e até 23/12/2026 para os encerrados no mês seguinte. A janela é fixa e não avança com a data da atualização.

> A consulta consolidada **não substitui** as consultas individuais como referência técnica. Ela reaproveita os mesmos motores de cálculo; não reimplementa nenhuma regra.

**`docs/` — explicações.**

```text
docs/faia-calculation.md             como o FAIA é calculado
docs/farc-calculation.md             como o FARC é calculado
powerbi/FeriadosTCU.m                o calendário de feriados e pontos facultativos (cópia da consulta FeriadosTCU do PBIX)
powerbi/powerbi-query.md             a consulta do painel: período, manutenção de ciclos e feriados, colunas
powerbi/documentacao-powerbi-a2b.html a mesma documentação do painel, para o visual HTML Content
```

**Feriados — consulta `FeriadosTCU`, `tools/` e `powerbi/*.m`.** Os feriados
e pontos facultativos ficam na consulta `FeriadosTCU` do PBIX (cópia
versionada em `powerbi/FeriadosTCU.m`; o mesmo calendário da Virtual TI,
Decision e Protect4, com uma cópia em cada PBIX). É texto simples, em duas
seções: feriados fixos como `DD-MM` e datas de um ano como `DD-MM-AAAA`
(regras completas em [`powerbi/powerbi-query.md`](powerbi/powerbi-query.md), seção 14).
Para incluir um feriado: alterar a consulta `FeriadosTCU` no Power BI Desktop,
atualizar e salvar o PBIX (no Service, vale depois de publicar o PBIX); depois
copiar para `powerbi/FeriadosTCU.m` e rodar `tools/atualizar_calendario_sql.ps1`,
que grava a cópia usada pelos SQL executados sozinhos no SSMS.

```text
powerbi/FeriadosTCU.m                calendário de feriados e pontos facultativos do TCU (DD-MM, DD-MM-AAAA)
powerbi/consulta_faia_farc_power_bi.m consulta do painel (Power Query M): calendário FeriadosTCU + SQL
tools/executar_consulta.ps1          executa queries/ com os feriados de powerbi/FeriadosTCU.m
tools/gerar_powerbi_m.ps1            gera powerbi/*.m a partir do SQL de referência do painel
tools/atualizar_calendario_sql.ps1   copia o calendário para o bloco CALENDARIO PADRAO dos SQL
tools/verificar_feriados.ps1         valida o calendário e a sincronia dos repositórios
tools/feriados.ps1                   leitura e validação do calendário (uso interno)
```

Passo a passo e falhas em [`powerbi/powerbi-query.md`](powerbi/powerbi-query.md#14-feriados-no-painel-feriadostcu).

[Documentação da consulta do Power BI](powerbi/powerbi-query.md)

As planilhas em `analysis/` guardam as comparações usadas na validação dos resultados.

## Consultas de apoio

A pasta `support/` contém consultas auxiliares usadas durante análise e depuração.

| Arquivo | Uso |
|---|---|
| `support/consulta_logs_chamados_listados.sql` | Lista todos os logs dos chamados informados |
| `support/consulta_status_chamados.sql` | Lista os status cadastrados no SDM |
| `support/consulta_status_hold.sql` | Mostra cada status e o flag `cr_stat.hold`, que indica se ele para o relógio do SLA. O FARC não usa esse flag: os status que contam são uma lista explícita (ver [cálculo do FARC](docs/farc-calculation.md)) |
| `support/consulta_tipos_chamado.sql` | Lista os tipos de chamado e suas quantidades |

Essas consultas não calculam FAIA nem FARC. Elas servem para investigar chamados, conferir códigos e entender registros da base.

## Como usar as consultas

1. Abra o arquivo SQL do fornecedor e indicador desejado.
2. Ajuste o período de apuração nos parâmetros de data.
3. Mantenha `@MostrarDiagnostico = 0` para uso normal no relatório.
4. Execute pelo script, que lê os feriados de `powerbi/FeriadosTCU.m` e grava o resultado em CSV: `.\tools\executar_consulta.ps1 -Consulta .\queries\<consulta>.sql -Saida C:\temp\a2b` (`-GerarSql` gera uma cópia para o SSMS). Aberto direto no SSMS, sem o script, o arquivo roda com o calendário do bloco `CALENDARIO PADRAO` (cópia de `powerbi/FeriadosTCU.m`).
5. Exporte o resultado.
6. Compare com os arquivos recebidos do fornecedor.
7. Salve a análise na pasta `analysis/` correspondente.

Quando houver divergência, use `@MostrarDiagnostico = 1` para retornar tabelas intermediárias de conferência.

## Parâmetros comuns

**Consultas individuais** (`queries/`):

```sql
DECLARE @InicioBrasil datetime2(0) = '2026-03-24 00:00:00';  -- inclusivo
DECLARE @FimBrasil    datetime2(0) = '2026-04-23 23:59:59';  -- INCLUSIVO
DECLARE @MostrarDiagnostico bit = 0;
```

- `@InicioBrasil` e `@FimBrasil` definem o período, pela data de fechamento. O fim é **inclusivo**, por isso termina em `23:59:59`. Para um ciclo, use do dia 24 ao dia 23.
- `@MostrarDiagnostico = 0` retorna apenas o resultado final; `1` retorna informações extras para investigação.

**Consulta do painel** (`powerbi/`):

- `@PBI_InicioBrasil` e `@PBI_FimBrasilExclusivo` — a janela congelada `[24/11/2025 00:00, 24/12/2026 00:00)`, pelo fechamento; `@PBI_CorteContratoBrasil` — o corte de pertencimento, abertura original antes de `25/11/2026 00:00`. Não são parâmetros de manutenção: não devem ser alterados. Valem apenas para esta consulta; as individuais usam `@InicioBrasil`/`@FimBrasil`.
- Feriados: vêm do **calendário do TCU** (consulta `FeriadosTCU` do PBIX; cópia em `powerbi/FeriadosTCU.m`; o mesmo da Virtual TI, Decision e Protect4), pelo parâmetro `@Feriados`, nas três consultas (painel e individuais); o bloco `[S.2]` só valida e monta `#PBI_FeriadosFixos` e `#PBI_FeriadosPorData`. Datas só com fonte oficial do TCU. Regras e passo a passo em [`powerbi/powerbi-query.md`](powerbi/powerbi-query.md#14-feriados-no-painel-feriadostcu).

## Fluxo de validação

O fluxo esperado é:

```text
consulta SQL → resultado exportado → comparação com relatório do fornecedor → planilha em analysis/ → ajuste ou confirmação da regra
```

As planilhas de análise servem para registrar se os resultados da consulta bateram com os arquivos usados como referência.

## Convenções do projeto

- `queries/`: consultas individuais, referência técnica de cada indicador.
- `powerbi/`: consulta do painel.
- `docs/`: explicações das regras, dos cálculos e do painel, inclusive a versão HTML.
- `analysis/`: arquivos de comparação e validação.
- `project-context/`: Histórico Mestre da A2B.
- `support/`: consultas auxiliares.

Ao alterar uma regra de cálculo, atualize também a documentação correspondente em `docs/`.

Ao validar um novo ciclo, salve a planilha na pasta `analysis/`.

## Nome do painel: A2B (e o registro de 2026-12-08)

**Registro histórico (2026-12-08 a 2026-12-10).** Nesse período o nome visível do fornecedor era **Protect4**, que aparecia em títulos, rótulos, documentação e painéis. **A2B** era tratado como nome antigo e ficava só onde é identificador técnico. A troca de 2026-12-08 mexeu só em texto visível; nenhum identificador técnico mudou.

**Desde 2026-12-11.** O painel deste repositório, do Contrato 34/2020, volta a ser identificado como **A2B** em títulos, rótulos e documentação. **Protect4** passa a ser o nome do painel do Contrato 44/2026 (`Extracao_de_dados_Protect4`). Continuam como estão, porque são identificadores técnicos ou registros históricos:

- o grupo no SDM, `Fornecedores - A2B`, e o UUID `0xCE4FDD26D5053545BF4A11332BB07485`;
- as categorias `A2B.*` e os padrões `LIKE` que as encontram;
- os nomes dos arquivos (`consulta_faia_a2b_protect4.sql`, `consulta_farc_a2b_protect4.sql`, `documentacao-powerbi-a2b.html`...) e das tabelas temporárias;
- o texto das consultas SQL e do `.m`, inclusive comentários e literais como `N'Grupo atual Protect4'`. Eles precisam continuar idênticos à consulta nativa aprovada no painel, e mudá-los exigiria atualizar e reaprovar o painel no Power BI;
- registros históricos, que descrevem a época em que foram escritos.

## Histórico Mestre

O histórico do projeto fica em
[`project-context/A2B-HISTORICO-CONTEXTO-MESTRE.md`](project-context/A2B-HISTORICO-CONTEXTO-MESTRE.md).

- Ele é **append-only**: cada intervenção vira uma seção nova, e seções antigas não são reescritas.
- Trabalhos da A2B atualizam **somente** este histórico. COI e Decision mantêm o seu, nos respectivos repositórios.
- As seções anteriores à separação dos repositórios foram herdadas do documento compartilhado da época de `Queries` e contêm registros de Decision e COI. Elas são mantidas como **legado histórico**, sem reescrita. Caminhos citados nelas (`protect4/…`, `docs/project-context/`, …) descrevem a estrutura da época.
- O arquivo se chamava `FAIA-FARC-HISTORICO-CONTEXTO-MESTRE.md`, nome herdado do documento compartilhado; foi renomeado em 2026-09-18.

