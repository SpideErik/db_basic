$files = @(
    "stage-01.md",
    "stage-02.md",
    "stage-03.md",
    "stage-04.md",
    "stage-05.md"
)

pandoc $files `
    -o "generate/report.docx" `
    --lua-filter="generate/extra.lua" `
    --reference-doc="generate/reference.docx" `
    --toc `
    --toc-depth=2 `
    -V lang=ru-RU

Write-Host "Готово: report.docx" -ForegroundColor Green
