# Written by {{name}}. New shells pick up new colours.
# A shell inside a shell starts again from what was there before, so this does not grow.
: "${_{{name_file}}_fzf_base=$FZF_DEFAULT_OPTS}"
export _{{name_file}}_fzf_base
export FZF_DEFAULT_OPTS="$_{{name_file}}_fzf_base --color=fg:{{colors.on_surface.default.hex}},bg:{{colors.surface.default.hex}},hl:{{colors.primary.default.hex}},fg+:{{colors.on_surface.default.hex}},bg+:{{colors.surface_container_high.default.hex}},hl+:{{colors.primary.default.hex}},info:{{colors.on_surface_variant.default.hex}},prompt:{{colors.primary.default.hex}},pointer:{{colors.primary.default.hex}},marker:{{colors.tertiary.default.hex}},spinner:{{colors.primary.default.hex}},header:{{colors.on_surface_variant.default.hex}},border:{{colors.outline_variant.default.hex}}"
