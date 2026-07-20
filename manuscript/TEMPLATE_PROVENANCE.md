# Proveniência dos arquivos de template RBFin

## Estado dos artefatos

| Arquivo local | Estado | Tamanho | SHA-256 |
|---|---|---:|---|
| `rbfin.cls` | conteúdo textual recuperado do pacote local original | 12.661 bytes | `9eef7218d265ad003435ddc428e274152021cfae1fe27fbc282d320e2316f103` |
| `dcu-rbfin.bst` | substituto local compatível: `dcu.bst` do pacote Harvard/TeX Live 2025, adaptado para hyperlinks de título por DOI/URL | 26.142 bytes | `e6444388012a5ae1ff9eb742b3f3f269e143a10b1d11fd0c196e66165e113f5f` |

### `rbfin.cls`

O histórico local do projeto registra que o arquivo original estava no diretório posteriormente excluído `ambiental_retorno_acionario/manuscript/Brazilian Review of Finance TEMPLATE/rbfin.cls`.

O artefato original tinha 12.625 bytes e timestamp `2023-03-06 12:19:56`. O diretório foi posteriormente excluído, mas o conteúdo integral da classe sobreviveu em duas saídas de terminal sobrepostas, geradas pelas chamadas abaixo na sessão Codex `019dd7af-9ea2-7290-b3a5-e7ae16482801`:

- `Get-Content -Path 'rbfin.cls' -TotalCount 240`
- `Get-Content -Path 'rbfin.cls' | Select-Object -Skip 230 -First 180`

As evidências preservadas são:

- `archive/session_log_recovery/evidence_outputs/019dd7af-9ea2-7290-b3a5-e7ae16482801_L16795_call_EhsrH8HaXHFVvwj5hCNwBgpX_Get-Content.txt`  
  SHA-256: `45e25cece3970637b20958a95ddb0bd1bcdc121cdf7ff955fb840797c49f09e4`
- `archive/session_log_recovery/evidence_outputs/019dd7af-9ea2-7290-b3a5-e7ae16482801_L16802_call_3E6F5Ko5ufp42yiUndE14oV5_Get-Content.txt`  
  SHA-256: `9a0f5dad0a1c29ca9384764001e8ea19d2ed64aac8be179848deb3fdd7366325`

Os dez registros sobrepostos foram deduplicados. O conteúdo foi gravado em UTF-8/LF; por isso o arquivo recuperado não é byte a byte idêntico ao antigo arquivo de 12.625 bytes, embora preserve suas 333 linhas de fonte. O cabeçalho identifica a classe como uma versão atualizada do documento original de Eduardo Horta, datado de 2020-07-02. O arquivo não traz uma licença explícita própria; ele deve ser usado no âmbito da preparação deste artigo e não deve ser redistribuído como template independente sem confirmação da RBFin.

A origem editorial é corroborada pelo [template atual da Brazilian Review of Finance no Overleaf](https://www.overleaf.com/latex/templates/brazilian-review-of-finance-a-template/hzwtyhsyrbhs) e pelas [instruções oficiais da revista](https://rbfin.sbfin.org.br/en/submissions), que remetem ao template RBFin.

### `dcu-rbfin.bst`: substituto local compatível

O histórico registra o `dcu-rbfin.bst` original com 25.790 bytes e timestamp `2023-03-06 12:19:56`, além de compilações BibTeX bem-sucedidas, mas seu conteúdo não foi impresso nas sessões preservadas e o ZIP que o continha também foi excluído.

Para desbloquear a compilação local, foi copiado o `dcu.bst` padrão do pacote `harvard` da distribuição TeX Live 2025, obtido de:

`https://ftp.tu-chemnitz.de/pub/tug/historic/systems/texlive/2025/tlnet-final/archive/harvard.tar.xz`

O cabeçalho original do `dcu.bst`, inclusive suas condições de cópia/modificação, foi mantido integralmente. O nome `dcu-rbfin.bst` não é um dos nomes reservados listados nesse cabeçalho.

O substituto recebeu uma adaptação mínima que envolve cada título em `\\href`: o resolvedor persistente `https://doi.org/` é preferido quando há campo `doi`, e o campo `url` é usado como alternativa. A compilação final foi auditada com 30 referências citadas e 30 destinos de título corretos (29 DOI e a URL JSTOR de MacKinlay). A entrada não citada de Souza et al. (2025), sem DOI ou URL, permanece deliberadamente sem hyperlink caso venha a ser usada no futuro.

Este arquivo torna o projeto local autocontido e preserva o formato Harvard/DCU básico, mas não deve ser confundido com uma cópia byte a byte do estilo oficial da RBFin. A produção da revista pode substituí-lo por seu `dcu-rbfin.bst` mantido internamente; os campos `doi` e `url` corretos permanecem em `references.bib` para essa compilação editorial.

## Comandos recomendados

Executar na pasta `manuscript/revised`:

```powershell
latexmk -pdf -interaction=nonstopmode -halt-on-error main.tex
```

O `latexmk` chama `pdflatex`, `bibtex` e as passagens adicionais necessárias. Para diagnóstico manual equivalente:

```powershell
pdflatex -interaction=nonstopmode -halt-on-error main.tex
bibtex main
pdflatex -interaction=nonstopmode -halt-on-error main.tex
pdflatex -interaction=nonstopmode -halt-on-error main.tex
```

Limpeza dos artefatos intermediários:

```powershell
latexmk -C main.tex
```
