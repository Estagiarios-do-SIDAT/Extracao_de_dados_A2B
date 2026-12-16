<#
.SYNOPSIS
    Gera a consulta do Power BI (powerbi/*.m, Power Query M) a partir do SQL-fonte.

.DESCRIPTION
    O .m e a consulta do Power BI de cada tabela: e ele que se cola no Editor
    Avancado. O SQL-fonte (em queries/) e a consulta de referencia, usada
    tambem para testes; ele nao se cola no Power BI.

    Carga: SEMPRE completa (importacao convencional). A atualizacao incremental
    foi removida em 15/12/2026 para que o PBIX completo possa ser baixado do
    Power BI Service; SQL com @RangeStart/@RangeEnd e recusado.

    Calendario (Horario TCU): o calculo acontece no SQL Server. Se o SQL usa
    @Feriados, o codigo M gerado:
      1. le o texto do calendario da consulta FeriadosTCU do proprio PBIX
         (Consulta Nula, nao carregada; versionada em powerbi/FeriadosTCU.m).
         Nenhum arquivo, SharePoint ou endereco web e lido;
      2. valida cada linha com as regras de tools/feriados.ps1 e falha a
         atualizacao com mensagem clara em qualquer problema (nunca volta a um
         calendario padrao);
      3. envia a lista ao SQL como PARAMETRO @Feriados (JSON), sem concatenar
         texto do calendario no SQL;
      4. executa a consulta (Value.NativeQuery) e devolve o mesmo resultado.
    O bloco "-- >>> CALENDARIO PADRAO" ... "-- <<< CALENDARIO PADRAO" do SQL
    (que declara @Feriados para a execucao avulsa no SSMS) e REMOVIDO: no
    Power BI vale so o calendario do PBIX. SQL que nao usa @Feriados gera um
    .m sem calendario.

    Periodo: se o SQL-fonte tiver um bloco entre "-- >>> PERIODO POWER BI" e
    "-- <<< PERIODO POWER BI" (comentado com /* */), o gerador troca por ele o
    bloco entre "-- >>> PERIODO REFERENCIA" e "-- <<< PERIODO REFERENCIA".
    Assim a consulta de referencia e a do Power BI saem do mesmo arquivo e so o
    periodo muda. Sem esses marcadores, o SQL-fonte entra inteiro.

    O SQL entra no M como texto literal. Altere sempre o SQL-fonte e gere de
    novo; tools/verificar_feriados.ps1 acusa .m desatualizado.

.EXAMPLE
    .\tools\gerar_powerbi_m.ps1 -Consulta .\queries\consulta_faia_farc_painel.sql -Saida .\powerbi\consulta_faia_farc_power_bi.m
#>
param(
    [Parameter(Mandatory = $true)][string]$Consulta,
    [string]$Saida,
    [switch]$SomenteTexto
)
$ErrorActionPreference = 'Stop'
$Ferramentas = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Definition }
. (Join-Path $Ferramentas 'feriados.ps1')

$caminho = (Resolve-Path -LiteralPath $Consulta).Path
$repo = Split-Path -Parent (Split-Path -Parent $caminho)
$fonteRel = $caminho.Substring($repo.Length + 1).Replace('\', '/')
if (-not $Saida -and -not $SomenteTexto) { throw 'Informe -Saida (ex.: .\powerbi\<consulta>_power_bi.m).' }
$sql = [System.IO.File]::ReadAllText($caminho, [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")
if ($Saida -and -not [System.IO.Path]::IsPathRooted($Saida)) { $Saida = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Saida)) }

# Periodo do Power BI (ver .DESCRIPTION).
$blocoPbi = [regex]::Match($sql, '(?ms)^-- >>> PERIODO POWER BI.*?^-- <<< PERIODO POWER BI[^\n]*\n')
if ($blocoPbi.Success) {
    $blocoRef = [regex]::Match($sql, '(?ms)^-- >>> PERIODO REFERENCIA.*?^-- <<< PERIODO REFERENCIA[^\n]*\n')
    if (-not $blocoRef.Success) { throw "SQL-fonte com bloco PERIODO POWER BI e sem bloco PERIODO REFERENCIA: $caminho" }
    $pbi = (@($blocoPbi.Value -split "`n" | Where-Object { $_.Trim() -ne '/*' -and $_.Trim() -ne '*/' })) -join "`n"
    $sql = $sql.Replace($blocoRef.Value, '').Replace($blocoPbi.Value, $pbi)
}

# Atualizacao incremental: removida (ver .DESCRIPTION).
if ($sql -match '@Range(Start|End)\b') {
    throw "SQL-fonte com @RangeStart/@RangeEnd: a atualizacao incremental foi removida (carga completa). Tire os parametros de particao: $caminho"
}

# Calendario: so quando o SQL usa @Feriados; o bloco padrao sai.
$sql = Remove-BlocoCalendario -Sql $sql -Origem $caminho
$usaCalendario = $sql.Contains('@Feriados')

# Literal M: aspas duplas viram "" e "#(" vira "#(#)(" (inicio de escape no M).
$literal = $sql.Replace('"', '""').Replace('#(', '#(#)(')

if ($usaCalendario) {
    $titulo = 'consulta do relatorio, com o calendario FeriadosTCU deste PBIX'
    $uso = @"
// Uso (uma vez): Power Query > Pagina Inicial > Nova Fonte > Consulta Nula >
// Editor Avancado > colar este arquivo inteiro. Requer a consulta FeriadosTCU
// no mesmo PBIX (powerbi/FeriadosTCU.m, Consulta Nula, sem carregar).
// Credenciais: SQL Server como hoje. Carga completa (sem atualizacao
// incremental).
//
// Feriados: a cada atualizacao o texto da consulta FeriadosTCU e lido e
// validado. Qualquer problema (consulta que nao devolve texto, calendario
// vazio, data invalida ou repetida, secao desconhecida, calendario sem datas)
// FALHA a atualizacao com mensagem; o relatorio nunca e calculado com zero
// feriados nem com um calendario padrao.
"@
    $passos = @"
            Falha = (mensagem as text) => error Error.Record("Feriados", mensagem),

            // ---- Calendario: consulta FeriadosTCU deste PBIX -----------------
            // Mesmas regras de tools/feriados.ps1: so contam linhas que tem
            // apenas uma data; DD-MM na secao "## Feriados Fixos" e DD-MM-AAAA
            // nas secoes com ano; titulos, linhas vazias e paragrafos sao
            // ignorados. Saida para o SQL: MM-DD e AAAA-MM-DD.
            Calendario = FeriadosTCU,
            Texto =
                if not (Calendario is text) then
                    Falha("A consulta FeriadosTCU deve devolver texto (o calendario no formato do feriados.txt), entre aspas.")
                else if Text.Contains(Calendario, "#(FFFD)") or Text.Contains(Calendario, "#(0000)") then
                    Falha("Calendario FeriadosTCU com caracteres invalidos.")
                else if Text.Trim(Calendario) = "" then Falha("Calendario FeriadosTCU vazio.")
                else Text.Replace(Calendario, "#(FEFF)", ""),
            SemAcento = (s as text) as text => List.Accumulate(
                {{"#(00E1)", "a"}, {"#(00E0)", "a"}, {"#(00E2)", "a"}, {"#(00E3)", "a"}, {"#(00E9)", "e"}, {"#(00EA)", "e"},
                 {"#(00ED)", "i"}, {"#(00F3)", "o"}, {"#(00F4)", "o"}, {"#(00F5)", "o"}, {"#(00FA)", "u"}, {"#(00E7)", "c"}},
                s, (acc, par) => Text.Replace(acc, par{0}, par{1})),
            NomeSecao = (s as text) as text =>
                Text.Combine(List.Select(Text.SplitAny(SemAcento(Text.Lower(Text.Trim(s))), " #(tab)"), each _ <> ""), " "),
            // Formato novo: "Feriados Fixos" e "Feriados moveis/diferenciados e
            // pontos facultativos". Formato antigo (retrocompatibilidade): as
            // duas ultimas separadas. Misturar os formatos, ou repetir uma
            // secao, e erro.
            Secoes = [
                #"feriados fixos" = "Feriado fixo",
                #"feriados moveis/diferenciados e pontos facultativos" = "Feriado m#(00F3)vel/diferenciado ou ponto facultativo",
                #"feriados moveis/diferenciados" = "Feriado m#(00F3)vel/diferenciado",
                #"pontos facultativos" = "Ponto facultativo"
            ],
            SoDigitos = (s as text) => Text.Length(s) > 0 and Text.Length(Text.Select(s, {"0".."9"})) = Text.Length(s),
            Dois = (n as number) => Text.PadStart(Text.From(n), 2, "0"),
            EhFixo = (s as text) => Text.Length(s) = 5 and Text.At(s, 2) = "-" and SoDigitos(Text.Start(s, 2) & Text.End(s, 2)),
            EhDatada = (s as text) => Text.Length(s) = 10 and Text.At(s, 2) = "-" and Text.At(s, 5) = "-"
                and SoDigitos(Text.Start(s, 2) & Text.Middle(s, 3, 2) & Text.End(s, 4)),
            PareceData = (s as text) => Text.Length(s) > 0 and SoDigitos(Text.Start(s, 1))
                and Text.Select(s, {"0".."9", "-", "/", ".", " ", "#(tab)"}) = s,
            Erro = (e as record, n as number, msg as text) => e & [erros = e[erros] & {"linha " & Text.From(n) & ": " & msg}],
            Item = (e as record, n as number, original as text, data as text) =>
                let anterior = List.Select(e[itens], each _[data] = data) in
                if List.IsEmpty(anterior) then e & [itens = e[itens] & {[data = data, descricao = Record.Field(Secoes, e[secao]), linha = n]}]
                else Erro(e, n, "data '" & original & "' repetida (ja na linha " & Text.From(anterior{0}[linha]) & ")"),
            Linhas = List.Buffer(Lines.FromText(Texto)),
            Estado = List.Accumulate(List.Positions(Linhas), [secao = null, itens = {}, erros = {}, vistas = []], (e, i) =>
                let
                    n = i + 1,
                    t = Text.Trim(Linhas{i}),
                    titulo = if Text.StartsWith(t, "##") and Text.Trim(Text.Range(t, 2)) <> "" then NomeSecao(Text.Range(t, 2)) else null
                in
                    if titulo <> null then
                        (if not Record.HasFields(Secoes, titulo) then Erro(e & [secao = null], n, "secao desconhecida '" & t & "'")
                         else if Record.HasFields(e[vistas], titulo) then
                            Erro(e & [secao = titulo], n, "secao repetida '" & t & "' (ja na linha " & Text.From(Record.Field(e[vistas], titulo)) & ")")
                         else e & [secao = titulo, vistas = e[vistas] & Record.AddField([], titulo, n)])
                    else if EhFixo(t) then
                        (if e[secao] <> "feriados fixos" then Erro(e, n, "feriado fixo '" & t & "' fora da secao '## Feriados Fixos'")
                         else
                            let d = try #date(2000, Number.From(Text.End(t, 2)), Number.From(Text.Start(t, 2))) otherwise null in
                            if d = null then Erro(e, n, "data invalida '" & t & "' (use DD-MM)")
                            else Item(e, n, t, Dois(Date.Month(d)) & "-" & Dois(Date.Day(d))))
                    else if EhDatada(t) then
                        (if e[secao] = null or e[secao] = "feriados fixos" then
                            Erro(e, n, "data '" & t & "' fora das secoes de datas com ano")
                         else
                            let d = try #date(Number.From(Text.End(t, 4)), Number.From(Text.Middle(t, 3, 2)), Number.From(Text.Start(t, 2))) otherwise null in
                            if d = null then Erro(e, n, "data invalida '" & t & "' (use DD-MM-AAAA)")
                            else Item(e, n, t, Text.PadStart(Text.From(Date.Year(d)), 4, "0") & "-" & Dois(Date.Month(d)) & "-" & Dois(Date.Day(d))))
                    else if PareceData(t) then Erro(e, n, "formato invalido '" & t & "' (use DD-MM ou DD-MM-AAAA)")
                    else e),
            Mistura = Record.HasFields(Estado[vistas], "feriados moveis/diferenciados e pontos facultativos")
                and (Record.HasFields(Estado[vistas], "feriados moveis/diferenciados") or Record.HasFields(Estado[vistas], "pontos facultativos")),
            ErrosFinais = Estado[erros] & (if Mistura then {"secoes do formato novo e do antigo no mesmo calendario: use so '## Feriados moveis/diferenciados e pontos facultativos' (ou, no formato antigo, '## Feriados moveis/diferenciados' e '## Pontos Facultativos')"} else {}),
            // Forca a validacao de TODAS as linhas antes de chamar o SQL.
            Validas =
                if not List.IsEmpty(ErrosFinais) then Falha("Calendario FeriadosTCU invalido: " & Text.Combine(ErrosFinais, "; "))
                else if List.IsEmpty(Estado[itens]) then Falha("Calendario FeriadosTCU sem nenhuma data.")
                else Estado[itens],
            ParaSql = List.Transform(Validas, each [data = _[data], descricao = _[descricao]]),
            FeriadosJson = Text.FromBinary(Json.FromValue(ParaSql), TextEncoding.Utf8),

            // ---- Consulta SQL ($fonteRel) ----------------------------
            SqlTexto = "$literal",
            Resultado = Value.NativeQuery(Sql.Database("bdados-14r", "mdb"), SqlTexto, [Feriados = FeriadosJson], [EnableFolding = false])
"@
} else {
    $titulo = 'consulta do relatorio (sem calendario)'
    $uso = @"
// Uso (uma vez): Power Query > Pagina Inicial > Nova Fonte > Consulta Nula >
// Editor Avancado > colar este arquivo inteiro. Credenciais: SQL Server como
// hoje. Carga completa (sem atualizacao incremental). Esta consulta nao usa o
// calendario de feriados.
"@
    $passos = @"
            // ---- Consulta SQL ($fonteRel) ----------------------------
            SqlTexto = "$literal",
            Resultado = Value.NativeQuery(Sql.Database("bdados-14r", "mdb"), SqlTexto, null, [EnableFolding = false])
"@
}

$m = @"
// =============================================================================
// Power BI - $titulo
// Fonte SQL: $fonteRel
//
// GERADO por tools/gerar_powerbi_m.ps1 a partir de $fonteRel.
// Nao edite este arquivo: altere o SQL-fonte e gere de novo.
//
$uso
// =============================================================================
let
    Fonte =
        let
            // Servidor e banco da consulta SQL: os mesmos da fonte atual do
            // relatorio (fixos no fim, em Sql.Database).
$passos
        in
            Resultado
in
    Fonte
"@

if ($SomenteTexto) { return $m }
[System.IO.File]::WriteAllText($Saida, $m.Replace("`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Gerado: $Saida"
