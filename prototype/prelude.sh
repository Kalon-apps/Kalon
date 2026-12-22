#!/bin/bash
# Turns prelude.lua into prelude.h, which the extension helper is built with. Does nothing when it is up to date.
cd "$(dirname "$0")/Sources/dbar-lua"
[ prelude.h -nt prelude.lua ] || xxd -i prelude.lua > prelude.h
