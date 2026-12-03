vim.o.background = "light"

require("everforest").setup({
  background = "medium",
  on_highlights = function(hl, palette)
    local blend = require("everforest.colour_utility").blend
    -- Subtle per-level heading bars: accent tinted ~13% into bg0.
    -- Fg groups color the icon/sign; heading text stays treesitter @markup.heading.
    local accents = {
      palette.red,
      palette.orange,
      palette.yellow,
      palette.green,
      palette.blue,
      palette.purple,
    }
    hl.Folded = { fg = palette.grey1, bg = "NONE", italic = true }
    for i, accent in ipairs(accents) do
      hl["RenderMarkdownH" .. i] = { fg = accent, bold = true }
      hl["RenderMarkdownH" .. i .. "Bg"] = { bg = blend(accent, 0.13, palette.bg0) }
    end
  end,
})

vim.cmd.colorscheme("everforest")
