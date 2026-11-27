#!/bin/bash
set -e
git clone --recursive --depth 1 https://github.com/theos/theos.git "$HOME/theos"
mkdir -p "$HOME/theos/sdks"
curl -L https://github.com/theos/sdks/archive/refs/heads/master.tar.gz | tar xz -C /tmp
mv /tmp/sdks-master/* "$HOME/theos/sdks/" || true
export THEOS="$HOME/theos"
export PATH="$THEOS/bin:$PATH"
make clean || true
make
SRC=$(find .theos -name '*.dylib' | head -n 1)
echo "built: $SRC"
mkdir -p dist
python3 patchdep.py "$SRC" dist/speedlimit.dylib "@loader_path/libsubstrate.dylib"
ls -l dist
git config user.name "github-actions[bot]"
git config user.email "actions@github.com"
git add -f dist/speedlimit.dylib
git commit -m "build speedlimit.dylib" || true
git push || true
