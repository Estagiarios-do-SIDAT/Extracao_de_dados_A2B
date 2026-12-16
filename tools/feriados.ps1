# Leitura e validacao do calendario de feriados do TCU (Horario TCU).
#
# Fonte do calendario (desde 15/12/2026): a consulta FeriadosTCU de cada PBIX,
# versionada em powerbi/FeriadosTCU.m (Consulta Nula que devolve o texto do
# calendario). O antigo docs/feriados.txt foi arquivado em docs/historico/ e
# nao e lido por nenhuma consulta nem ferramenta.
#
# Usado por executar_consulta.ps1, gerar_powerbi_m.ps1, atualizar_calendario_sql.ps1
# e verificar_feriados.ps1. Um unico calendario (o do TCU) para Virtual TI,
# Decision, A2B e Protect4. As regras sao as mesmas do codigo M do Power BI
# (powerbi/*.m):
#   - texto com DUAS secoes: "## Feriados Fixos" e
#     "## Feriados moveis/diferenciados e pontos facultativos"; o texto antes
#     da primeira secao e livre (explicacao);
#   - formato antigo (retrocompatibilidade): no lugar da segunda secao,
#     "## Feriados moveis/diferenciados" e "## Pontos Facultativos". Misturar
#     os dois formatos, ou repetir uma secao, e erro;
#   - so contam as linhas que tem APENAS uma data:
#       DD-MM       feriado fixo (vale todo ano), na secao "## Feriados Fixos";
#       DD-MM-AAAA  data de um ano, na(s) outra(s) secao(oes);
#     titulos, linhas vazias e paragrafos sao ignorados;
#   - linha que parece data mas esta fora do formato (2026-04-03, 3-4-2026,
#     03/04/2026), data inexistente (31-02-2026), data fora da secao certa,
#     secao desconhecida, data repetida, calendario vazio ou com codificacao
#     invalida interrompem tudo, com o numero da linha;
#   - calendario sem nenhuma data e erro: nunca se calcula com zero feriados.
# Saida normalizada para o SQL (parametro @Feriados, JSON): MM-DD para fixos e
# AAAA-MM-DD para datas com ano, com a secao como descricao.

# Secoes aceitas (nome comparado sem acento e sem diferenca de maiusculas) e a
# descricao enviada ao SQL para as datas de cada uma.
$script:SecoesFeriados = [ordered]@{
    'feriados fixos'                = 'Feriado fixo'
    'feriados moveis/diferenciados' = ('Feriado m{0}vel/diferenciado' -f [char]0x00F3)
    'pontos facultativos'           = 'Ponto facultativo'
    'feriados moveis/diferenciados e pontos facultativos' = ('Feriado m{0}vel/diferenciado ou ponto facultativo' -f [char]0x00F3)
}
# Formato novo x antigo: a secao unica de datas com ano nao convive com as duas
# secoes antigas.
$script:SecaoNovaFeriados = 'feriados moveis/diferenciados e pontos facultativos'
$script:SecoesAntigasFeriados = @('feriados moveis/diferenciados', 'pontos facultativos')

function ConvertTo-NomeSecao([string]$Texto) {
    $d = $Texto.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $d.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($c) }
    }
    return ($sb.ToString() -replace '\s+', ' ').Trim().ToLowerInvariant()
}

function Read-ArquivoFeriados {
    # Le um calendario em arquivo: powerbi/FeriadosTCU.m (a consulta do Power
    # BI; o texto e o literal entre aspas) ou um texto no formato do calendario
    # (por exemplo, o arquivo historico docs/historico/feriados.txt).
    param([Parameter(Mandatory = $true)][string]$Arquivo)
    if (-not (Test-Path -LiteralPath $Arquivo -PathType Leaf)) {
        throw "Arquivo de feriados nao encontrado: $Arquivo"
    }
    $caminho = (Resolve-Path -LiteralPath $Arquivo).Path
    $bytes = [System.IO.File]::ReadAllBytes($caminho)
    if ($bytes.Length -eq 0) { throw "Arquivo de feriados vazio: $caminho" }
    try {
        $texto = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes)
    } catch {
        throw "Arquivo de feriados com codificacao invalida (salve em UTF-8): $caminho"
    }
    $texto = $texto.TrimStart([char]0xFEFF)
    if ($texto.Contains([char]0)) { throw "Arquivo de feriados com codificacao invalida (salve em UTF-8, nao UTF-16): $caminho" }
    if ($caminho.ToLowerInvariant().EndsWith('.m')) { $texto = Get-TextoConsultaFeriados -Codigo $texto -Origem $caminho }
    return , (Read-TextoFeriados -Texto $texto -Origem $caminho)
}

function Get-TextoConsultaFeriados {
    # Extrai o texto do calendario da consulta FeriadosTCU (codigo M): o UNICO
    # literal de texto do bloco let, depois de "Calendario =". Trata os escapes
    # do M: "" (aspas), #(lf), #(cr), #(cr,lf), #(tab), #(#) e #(XXXX).
    param([Parameter(Mandatory = $true)][string]$Codigo, [string]$Origem = 'FeriadosTCU')
    $m = [regex]::Match($Codigo, '(?s)\bCalendario\s*=\s*"((?:[^"]|"")*)"')
    if (-not $m.Success) { throw "Consulta FeriadosTCU sem o literal 'Calendario = ""...""': $Origem" }
    $t = $m.Groups[1].Value.Replace('""', '"')
    $t = [regex]::Replace($t, '#\(([^)]*)\)', {
        param($x)
        $partes = $x.Groups[1].Value -split ','
        $saida = ''
        foreach ($p in $partes) {
            switch -Regex ($p.Trim()) {
                '^lf$' { $saida += "`n"; continue }
                '^cr$' { $saida += "`r"; continue }
                '^tab$' { $saida += "`t"; continue }
                '^#$' { $saida += '#('; continue }
                '^[0-9A-Fa-f]{4}$' { $saida += [string][char][Convert]::ToInt32($p.Trim(), 16); continue }
                default { throw "Escape M desconhecido '#($($x.Groups[1].Value))' na consulta FeriadosTCU: $Origem" }
            }
        }
        $saida })
    return $t
}

function Read-TextoFeriados {
    # Valida o texto do calendario (regras no topo deste arquivo).
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Texto, [string]$Origem = 'calendario')
    $caminho = $Origem
    $texto = $Texto.TrimStart([char]0xFEFF)
    if ($texto.Contains([char]0) -or $texto.Contains([char]0xFFFD)) { throw "Calendario de feriados com codificacao invalida: $caminho" }
    if ($texto.Trim() -eq '') { throw "Calendario de feriados vazio: $caminho" }

    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $estilo = [System.Globalization.DateTimeStyles]::None
    $erros = New-Object System.Collections.Generic.List[string]
    $saida = New-Object System.Collections.Generic.List[object]
    $vistos = @{}
    $secoesVistas = @{}
    $secao = $null
    $linhas = $texto -split "`r?`n"
    for ($i = 0; $i -lt $linhas.Count; $i++) {
        $n = $i + 1
        $t = $linhas[$i].Trim()
        if ($t -match '^##\s*(.+?)\s*$') {
            $nome = ConvertTo-NomeSecao $Matches[1]
            if ($script:SecoesFeriados.Contains($nome)) {
                if ($secoesVistas.ContainsKey($nome)) { $erros.Add("linha ${n}: secao repetida '$t' (ja na linha $($secoesVistas[$nome]))") }
                else { $secoesVistas[$nome] = $n }
                $secao = $nome
            }
            else { $erros.Add("linha ${n}: secao desconhecida '$t'") ; $secao = $null }
            continue
        }
        $dt = [datetime]::MinValue
        $norm = $null
        if ($t -match '^\d{2}-\d{2}$') {
            if ($secao -ne 'feriados fixos') { $erros.Add("linha ${n}: feriado fixo '$t' fora da secao '## Feriados Fixos'"); continue }
            if (-not [datetime]::TryParseExact("$t-2000", 'dd-MM-yyyy', $inv, $estilo, [ref]$dt)) { $erros.Add("linha ${n}: data invalida '$t' (use DD-MM)"); continue }
            $norm = $dt.ToString('MM-dd', $inv)
        } elseif ($t -match '^\d{2}-\d{2}-\d{4}$') {
            if ($null -eq $secao -or $secao -eq 'feriados fixos') { $erros.Add("linha ${n}: data '$t' fora das secoes de datas com ano"); continue }
            if (-not [datetime]::TryParseExact($t, 'dd-MM-yyyy', $inv, $estilo, [ref]$dt)) { $erros.Add("linha ${n}: data invalida '$t' (use DD-MM-AAAA)"); continue }
            $norm = $dt.ToString('yyyy-MM-dd', $inv)
        } elseif ($t -match '^\d[\d\s\-/\.]*$') {
            $erros.Add("linha ${n}: formato invalido '$t' (use DD-MM ou DD-MM-AAAA)"); continue
        } else {
            continue  # titulo, paragrafo ou linha vazia
        }
        if ($vistos.ContainsKey($norm)) { $erros.Add("linha ${n}: data '$t' repetida (ja na linha $($vistos[$norm]))"); continue }
        $vistos[$norm] = $n
        $saida.Add([pscustomobject]@{ Linha = $n; Data = $norm; Original = $t; Secao = $secao; Descricao = $script:SecoesFeriados[$secao] })
    }
    if ($secoesVistas.ContainsKey($script:SecaoNovaFeriados) -and @($script:SecoesAntigasFeriados | Where-Object { $secoesVistas.ContainsKey($_) }).Count -gt 0) {
        $erros.Add("secoes do formato novo e do antigo no mesmo arquivo: use so '## Feriados moveis/diferenciados e pontos facultativos' (ou, no formato antigo, '## Feriados moveis/diferenciados' e '## Pontos Facultativos')")
    }
    if ($erros.Count -gt 0) { throw ("Calendario de feriados invalido ({0}):`n  {1}" -f $caminho, ($erros -join "`n  ")) }
    if ($saida.Count -eq 0) { throw "Calendario de feriados sem nenhuma data: $caminho" }
    return , $saida.ToArray()
}

function Get-AvisosFeriados {
    # Redundancias que nao mudam o calculo: data com ano que cai num feriado fixo.
    param([Parameter(Mandatory = $true)][object[]]$Feriados)
    $fixos = @{}
    foreach ($f in $Feriados) { if ($f.Data.Length -eq 5) { $fixos[$f.Data] = $f.Linha } }
    $avisos = New-Object System.Collections.Generic.List[string]
    foreach ($f in $Feriados) {
        if ($f.Data.Length -eq 10 -and $fixos.ContainsKey($f.Data.Substring(5))) {
            $avisos.Add(("linha {0}: {1} coincide com o feriado fixo da linha {2} (redundante, sem dupla contagem)" -f $f.Linha, $f.Original, $fixos[$f.Data.Substring(5)]))
        }
    }
    return , $avisos.ToArray()
}

function Get-ListaFeriados {
    # Lista enviada ao SQL: uma entrada por data (data normalizada e descricao).
    param([Parameter(Mandatory = $true)][object[]]$Feriados)
    $lista = New-Object System.Collections.Generic.List[object]
    foreach ($f in $Feriados) { $lista.Add([pscustomobject]@{ data = $f.Data; descricao = $f.Descricao }) }
    return , $lista.ToArray()
}

function ConvertTo-FeriadosJson {
    param([Parameter(Mandatory = $true)][object[]]$Lista)
    return (ConvertTo-Json -InputObject @($Lista) -Compress)
}

# ---------------------------------------------------------------------------
# Calendario padrao embutido nos SQL (execucao avulsa no SSMS).
# Cada consulta de queries/ que usa @Feriados tem um bloco entre os marcadores
# abaixo que DECLARA @Feriados com uma copia do calendario. Assim o arquivo roda
# sozinho no SQL Server. O Power BI (powerbi/*.m, via gerar_powerbi_m.ps1) e o
# executar_consulta.ps1 REMOVEM o bloco e enviam @Feriados como parametro: o
# calendario informado substitui o padrao, nunca soma. Se o bloco ficar e o
# parametro tambem for enviado, o SQL Server recusa ("variavel ja declarada"):
# nunca ha mistura silenciosa. A copia e atualizada por
# tools/atualizar_calendario_sql.ps1 e conferida por tools/verificar_feriados.ps1.
# ---------------------------------------------------------------------------
$script:MarcaCalendarioIni = '-- >>> CALENDARIO PADRAO'
$script:MarcaCalendarioFim = '-- <<< CALENDARIO PADRAO'

function Get-RegexBlocoCalendario {
    return '(?ms)^-- >>> CALENDARIO PADRAO.*?^-- <<< CALENDARIO PADRAO[^\n]*\n'
}

function Remove-BlocoCalendario {
    # Tira o bloco do calendario padrao. Exige exatamente um bloco quando o SQL
    # usa @Feriados.
    param([Parameter(Mandatory = $true)][string]$Sql, [string]$Origem = 'SQL')
    $s = $Sql.Replace("`r`n", "`n")
    $blocos = [regex]::Matches($s, (Get-RegexBlocoCalendario))
    if ($blocos.Count -gt 1) { throw "Mais de um bloco CALENDARIO PADRAO: $Origem" }
    if ($blocos.Count -eq 0) {
        if ($s.Contains('@Feriados')) { throw "SQL usa @Feriados e nao tem o bloco CALENDARIO PADRAO (rode tools/atualizar_calendario_sql.ps1): $Origem" }
        return $s
    }
    $resto = $s.Remove($blocos[0].Index, $blocos[0].Length)
    if ($resto -match '(?im)^\s*DECLARE\s+@Feriados\b') { throw "DECLARE @Feriados fora do bloco CALENDARIO PADRAO: $Origem" }
    return $resto
}

function Get-JsonBlocoCalendario {
    # JSON do calendario declarado no bloco do SQL (para conferencia).
    param([Parameter(Mandatory = $true)][string]$Sql, [string]$Origem = 'SQL')
    $b = [regex]::Match($Sql.Replace("`r`n", "`n"), (Get-RegexBlocoCalendario))
    if (-not $b.Success) { return $null }
    $d = [regex]::Match($b.Value, "(?s)DECLARE @Feriados nvarchar\(max\) = N'(.*?)';\n")
    if (-not $d.Success) { throw "Bloco CALENDARIO PADRAO sem 'DECLARE @Feriados nvarchar(max) = N''...'';': $Origem" }
    return $d.Groups[1].Value.Replace("''", "'")
}

function New-BlocoCalendario {
    # Texto do bloco, uma data por linha, a partir da lista validada.
    param([Parameter(Mandatory = $true)][object[]]$Lista, [Parameter(Mandatory = $true)][string]$Fonte)
    $itens = @($Lista | ForEach-Object { '  ' + (ConvertTo-Json -InputObject $_ -Compress) })
    $json = "[`n" + ($itens -join ",`n") + "`n]"
    $linhas = @(
        ($script:MarcaCalendarioIni + ' (execucao avulsa) ' + ('-' * 36)),
        ('-- Copia do calendario FeriadosTCU (' + $Fonte + '), gerada por'),
        '-- tools/atualizar_calendario_sql.ps1. NAO edite as datas aqui: altere a',
        '-- consulta FeriadosTCU e rode o script. Serve so para o arquivo rodar sozinho',
        '-- no SQL Server (SSMS). O Power BI e o tools/executar_consulta.ps1 REMOVEM este',
        '-- bloco e enviam @Feriados como parametro: o calendario do PBIX substitui este,',
        '-- nunca soma. Formato: MM-DD = feriado fixo (todo ano); AAAA-MM-DD = data unica.',
        ("DECLARE @Feriados nvarchar(max) = N'" + $json.Replace("'", "''") + "';"),
        ($script:MarcaCalendarioFim + ' ' + ('-' * 55))
    )
    return (($linhas -join "`n") + "`n")
}
