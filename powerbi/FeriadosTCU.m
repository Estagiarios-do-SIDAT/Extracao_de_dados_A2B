// =============================================================================
// FeriadosTCU - calendario de feriados e pontos facultativos do TCU
//
// Consulta Nula (nao carregada no modelo) que devolve o TEXTO do calendario,
// no mesmo formato do antigo feriados.txt. E o UNICO ponto de manutencao do
// calendario neste PBIX: todas as consultas que calculam o Horario TCU leem
// esta consulta (nenhuma le arquivo, SharePoint ou endereco web). Cada PBIX
// tem a sua propria copia: altere em cada painel que usa o calendario.
//
// Como atualizar (Power BI Desktop):
//   Pagina Inicial > Transformar dados > consulta FeriadosTCU > Editor
//   Avancado > substitua o texto entre as aspas de Calendario (do CALENDARIO
//   ate a ultima data) pelo calendario novo > Concluido > Fechar e aplicar >
//   Atualizar > salvar o PBIX.
//   - Uma data por linha: DD-MM na secao "## Feriados Fixos" (vale todo
//     ano); DD-MM-AAAA na secao "## Feriados moveis/diferenciados e pontos
//     facultativos". Titulos, linhas vazias e paragrafos sao ignorados.
//   - Nao use aspas duplas nem a sequencia #( no texto.
//   - Data invalida, repetida, fora da secao, secao desconhecida ou
//     calendario sem datas FALHAM a atualizacao com a linha do problema; o
//     painel nunca e calculado com zero feriados nem volta a um calendario
//     padrao.
//   - Depois de alterar, copie esta consulta para powerbi/FeriadosTCU.m do
//     repositorio e rode tools/atualizar_calendario_sql.ps1 (copia usada
//     quando o SQL roda sozinho no SSMS). Ver powerbi/powerbi-query.md.
// =============================================================================
let
    Calendario = "
CALENDÁRIO DE FERIADOS E PONTOS FACULTATIVOS DO TCU
Datas fixas: DD-MM. Demais datas: DD-MM-AAAA.
Uma data por linha, sem comentários após a data.
Não alterar os títulos das seções.
Regras completas: powerbi/powerbi-query.md.


## Feriados Fixos

01-01
21-04
01-05
07-09
12-10
02-11
15-11
20-11
25-12


## Feriados móveis/diferenciados e pontos facultativos

Ano de 2025.
03-03-2025
04-03-2025
05-03-2025
17-04-2025
18-04-2025
02-05-2025
19-06-2025
20-06-2025
27-10-2025
21-11-2025
24-12-2025
26-12-2025
31-12-2025

Ano de 2026.
02-01-2026
16-02-2026
17-02-2026
18-02-2026
02-04-2026
03-04-2026
20-04-2026
04-06-2026
05-06-2026
29-06-2026
28-10-2026
24-12-2026
31-12-2026
"
in
    Calendario
