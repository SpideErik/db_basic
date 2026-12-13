local function make_underline(text, style)
    local xml = string.format(
        '<w:r><w:rPr><w:u w:val="%s"/></w:rPr><w:t xml:space="preserve">%s</w:t></w:r>',
        style,
        text
    )
    return pandoc.RawInline('openxml', xml)
end

local function process_inlines(inlines)
    local result = pandoc.List()
    local i = 1

    while i <= #inlines do
        local el = inlines[i]
        local u_style = nil

        if el.t == "RawInline" and el.format == "html" then
            if el.text:match("^<u%s*>$") then
                u_style = "single"
            elseif el.text:match("^<u%s+[^>]*dashed[^>]*>$") then
                u_style = "dash"
            elseif el.text:match("^<u%s+[^>]*>$") then
                u_style = "single"
            end
        end

        if u_style then
            local content = pandoc.List()
            local j = i + 1
            local closed = false

            while j <= #inlines do
                local curr = inlines[j]
                if curr.t == "RawInline" and curr.format == "html" and curr.text:match("^</u%s*>$") then
                    closed = true
                    break
                end
                content:insert(curr)
                j = j + 1
            end

            if closed then
                local plain_text = pandoc.utils.stringify(content)
                plain_text = plain_text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
                result:insert(make_underline(plain_text, u_style))
                i = j + 1
            else
                result:insert(el)
                i = i + 1
            end
        else
            result:insert(el)
            i = i + 1
        end
    end

    return result
end

function Inlines(inlines)
    return process_inlines(inlines)
end

function Table(el)
    for i, colspec in ipairs(el.colspecs) do
        el.colspecs[i] = { colspec[1], nil }
    end
    return el
end

local REPO_URL = "https://raw.githubusercontent.com/SpideErik/db_basic/prj-01/prj_01"
local MD_DIR = "docs" -- папка внутри репозитория, где лежат stage-01.md..stage-05.md

local function resolve_repo_path(base_dir, rel_path)
    local parts = {}
    for part in base_dir:gmatch("[^/]+") do
        table.insert(parts, part)
    end
    for part in rel_path:gmatch("[^/]+") do
        if part == ".." then
            if #parts > 0 then
                table.remove(parts)
            end
        elseif part ~= "." and part ~= "" then
            table.insert(parts, part)
        end
    end
    return table.concat(parts, "/")
end

function Link(el)
    -- Пропускаем якорные ссылки (#раздел) и полные URL (https://, mailto: и т.д.)
    if el.target:match("^#") or el.target:match("^[a-zA-Z][a-zA-Z0-9+.-]*:") then
        return el
    end

    -- Отделяем якорь, если ссылка вида ../sql/init.sql#L10
    local path_part, anchor = el.target:match("^([^#]*)(#.*)$")
    if not path_part then
        path_part = el.target
        anchor = ""
    end

    local resolved = resolve_repo_path(MD_DIR, path_part)
    if resolved == "" then
        el.target = REPO_URL .. anchor
    else
        el.target = REPO_URL .. "/" .. resolved .. anchor
    end

    return el
end
