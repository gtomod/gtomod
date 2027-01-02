#!/bin/bash
# Builds the plugins with clang and lld, the same bytes every time. Usage: bash build.sh <folder for the finished files>
set -e
here=$(cd "$(dirname "$0")" && pwd); out=${1:?folder}; work=$(mktemp -d)
mkdir -p "$out"
printf 'LIBRARY ntdll.dll\nEXPORTS\n__C_specific_handler\n' > "$work/ntdll.def" # Windows' own error handling, for gto-phone and gto-bodies
llvm-dlltool -m i386:x86-64 -d "$work/ntdll.def" -l "$work/ntdll.lib"
printf 'LIBRARY kernel32.dll\nEXPORTS\nVirtualAlloc\nVirtualFree\nVirtualProtect\nGetEnvironmentVariableW\nSetEnvironmentVariableW\nCreateDirectoryW\nCreateFileW\nReadFile\nWriteFile\nCloseHandle\nGetModuleHandleW\nGetProcAddress\nGetModuleFileNameW\nGetFileAttributesW\nDeleteFileW\nCreateThread\nWaitForSingleObject\n' > "$work/kernel32.def" # memory, its notes, and which runner it is, for gto-bodies
llvm-dlltool -m i386:x86-64 -d "$work/kernel32.def" -l "$work/kernel32.lib"
for name in gto-profile gto-limbs gto-phone gto-bodies; do
  parts=$name; [ $name = gto-bodies ] && parts="gto-bodies gto-pieces gto-arms gto-leans gto-cuts gto-depth gto-hair"
  objects=()
  for part in $parts; do
    clang --target=x86_64-pc-windows-msvc -std=c11 -O2 -Wall -Wextra -Werror -ffreestanding -fno-stack-protector \
      -mno-stack-arg-probe -fno-builtin -c "$here/$part.c" -o "$work/$part.obj"
    objects+=("$work/$part.obj")
  done
  lld-link /dll /noentry /nodefaultlib /Brepro /machine:x64 /subsystem:windows /noimplib "/out:$out/$name.asi" "${objects[@]}" "$work/ntdll.lib" "$work/kernel32.lib"
done
# gto-coop.asi asks Windows for everything else by name, so it starts with these three.
printf 'LIBRARY kernel32.dll\nEXPORTS\nLoadLibraryExW\nGetProcAddress\nGetTickCount64\n' > "$work/coop.def"
llvm-dlltool -m i386:x86-64 -d "$work/coop.def" -l "$work/coop.lib"
clang --target=x86_64-pc-windows-msvc -std=c11 -O2 -Wall -Wextra -Werror -ffreestanding -fno-stack-protector -mno-stack-arg-probe -fno-builtin -c "$here/gto-coop.c" -o "$work/a.obj"
lld-link /dll /noentry /nodefaultlib /Brepro /machine:x64 /subsystem:windows /noimplib "/out:$out/gto-coop.asi" "$work/a.obj" "$work/coop.lib"
rm -r "$work"
sha256sum "$out"/gto-*.asi
