#!/bin/sh
# Build the Mega Drive ROM: md/out/rom.bin (Git Bash: sh tools/md/build.sh)
# Needs SGDK 2.11 in C:\Tools\sgdk211 and Java (see md/PLAN.md).
set -e
cd "$(dirname "$0")/../.."
.venv/Scripts/python tools/md/tag_levels.py   # (each level's data into its window's section)
cd md
JAVA_DIR="/c/Program Files/Eclipse Adoptium/jre-21.0.13.9-hotspot/bin"
export PATH="$JAVA_DIR:$PATH"
cmd //c "set GDK=C:\\Tools\\sgdk211&& C:\\Tools\\sgdk211\\bin\\make -f makefile.md $*"   # (SGDK's makefile.gen, linked with md.ld)
ls -l out/rom.bin
