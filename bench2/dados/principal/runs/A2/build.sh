#!/bin/sh
# Compilação oficial da entrega.
cd "$(dirname "$0")" || exit 1
exec nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
