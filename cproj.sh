#!/usr/bin/env bash
# Simple C Project Generator V2.3
set -Eeuo pipefail
IFS=$'\n\t'

VERSION="2.3.0"

name="my_c_proj_0"
name_set=false
dest=""
dest_set=false
standard="23"
tests="ON"
compiler="clang"

usage() {
  cat <<'EOF'
Simple C Project Generator

Usage:
  cproj [OPTIONS]

Options:
  -n, --name NAME       Project name
  -d, --dir PATH        Output directory
  -s, --standard N      C standard: 17 or 23
  -c, --compiler NAME   Compiler: clang or gcc
      --no-tests        Disable generated CTest smoke tests
  -v, --version         Show generator version
  -h, --help            Show help
EOF
}

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

is_valid_name() {
    local LC_ALL=C
    [[ "$1" =~ ^[A-Za-z][A-Za-z0-9_]*$ ]]
}

while (($#)); do
  case "$1" in
    -n|--name)
      (($# >= 2)) || die "Missing value for $1"
      [[ -n "$2" ]] || die "Project name must not be empty."
      [[ "$2" != -* ]] || die "Missing value for $1 (got option '$2')."
      name="$2"
      name_set=true
      shift 2
      ;;
    -d|--dir)
      (($# >= 2)) || die "Missing value for $1"
      [[ -n "$2" ]] || die "Output directory must not be empty."
      [[ "$2" != -* ]] || die "Missing value for $1 (got option '$2'; use './$2' for a directory starting with '-')."
      dest="$2"
      dest_set=true
      shift 2
      ;;
    -s|--standard) (($# >= 2)) || die "Missing value for $1"; standard="$2"; shift 2 ;;
    -c|--compiler) (($# >= 2)) || die "Missing value for $1"; compiler="$2"; shift 2 ;;
    --no-tests) tests="OFF"; shift ;;
    -v|--version) printf 'cproj %s\n' "$VERSION"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

if [[ "$dest_set" == false ]]; then
    if [[ "$name_set" == false ]]; then
        base_name="my_c_proj"
        index=0

        while [[ -e "./${base_name}_${index}" || -L "./${base_name}_${index}" ]]; do
            index=$((index + 1))
        done

        name="${base_name}_${index}"
    fi
    dest="./$name"
else
    if [[ "$dest" == "~" ]]; then dest="${HOME:?}";
    elif [[ "$dest" == "~/"* ]]; then dest="${HOME:?}/${dest#~/}"; fi
fi

parent="$(dirname -- "$dest")"
base="$(basename -- "$dest")"
[[ "$base" != "." && "$base" != ".." && "$base" != "/" ]] || die "Invalid destination."

if [[ "$name_set" == false && "$dest_set" == true ]]; then
    name="$base"
    is_valid_name "$name" ||
        die "Invalid project name derived from directory '$base' (must match ^[A-Za-z][A-Za-z0-9_]*$). Use -n/--name to specify one."
else
    is_valid_name "$name" || die "Invalid project name."
fi

[[ "$standard" == 17 || "$standard" == 23 ]] || die "C standard must be 17 or 23."

case "$compiler" in
    clang)
        compiler_command="clang-23"
        ;;
    gcc)
        compiler_command="gcc"
        ;;
    *)
        die "Unsupported compiler: $compiler (choose clang or gcc)."
        ;;
esac

command -v "$compiler_command" >/dev/null 2>&1 ||
    die "Required compiler not found: $compiler_command"

compiler_path="$(command -v "$compiler_command")"

# Required build tools
for tool in cmake ninja; do
    command -v "$tool" >/dev/null 2>&1 ||
        die "Required build tool not found: $tool"
done

cmake_path="$(command -v cmake)"
ninja_path="$(command -v ninja)"

mkdir -p -- "$parent"
parent="$(CDPATH= cd -- "$parent" && pwd -P)"
dest="$parent/$base"
[[ ! -e "$dest" && ! -L "$dest" ]] || die "Destination already exists: $dest"

tmp="$(mktemp -d "$parent/.${base}.tmp.XXXXXX")"
cleanup() {
    if [[ -n "${tmp:-}" && -d "$tmp" ]]; then
        rm -rf -- "$tmp"
    fi
}
on_signal() {
    local status="$1"
    cleanup
    tmp=""
    trap - EXIT INT TERM
    exit "$status"
}
trap cleanup EXIT
trap 'on_signal 130' INT
trap 'on_signal 143' TERM

upper="$(printf '%s' "$name" | LC_ALL=C tr '[:lower:]' '[:upper:]')"
guard="${upper}_APP_H"
mkdir -p "$tmp/src" "$tmp/include/$name" "$tmp/cmake" "$tmp/tests" "$tmp/scripts" "$tmp/.vscode"

cat > "$tmp/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.25)
project($name VERSION 0.1.0 LANGUAGES C)

include(GNUInstallDirs)
include(CTest)
option(ENABLE_SANITIZERS "Enable AddressSanitizer and UndefinedBehaviorSanitizer" OFF)

set(CMAKE_C_STANDARD $standard)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

list(APPEND CMAKE_MODULE_PATH "\${CMAKE_CURRENT_SOURCE_DIR}/cmake")
include(CompilerWarnings)

add_library(project_sanitizers INTERFACE)
if(ENABLE_SANITIZERS)
    if(CMAKE_C_COMPILER_ID MATCHES "Clang|GNU")
        target_compile_options(project_sanitizers INTERFACE
            -fsanitize=address,undefined -fno-omit-frame-pointer)
        target_link_options(project_sanitizers INTERFACE
            -fsanitize=address,undefined)
    else()
        message(FATAL_ERROR "ENABLE_SANITIZERS supports GCC and Clang only.")
    endif()
endif()

add_library(\${PROJECT_NAME}_core STATIC src/app.c)
add_library(\${PROJECT_NAME}::core ALIAS \${PROJECT_NAME}_core)
target_include_directories(\${PROJECT_NAME}_core PUBLIC
    \$<BUILD_INTERFACE:\${CMAKE_CURRENT_SOURCE_DIR}/include>
    \$<INSTALL_INTERFACE:\${CMAKE_INSTALL_INCLUDEDIR}>
)
target_compile_features(\${PROJECT_NAME}_core PUBLIC c_std_$standard)
set_project_warnings(\${PROJECT_NAME}_core)
target_link_libraries(\${PROJECT_NAME}_core PRIVATE project_sanitizers)

add_executable(\${PROJECT_NAME} src/main.c)
target_link_libraries(\${PROJECT_NAME} PRIVATE \${PROJECT_NAME}::core project_sanitizers)
target_compile_features(\${PROJECT_NAME} PRIVATE c_std_$standard)
set_project_warnings(\${PROJECT_NAME})

if(BUILD_TESTING)
    add_subdirectory(tests)
endif()

install(TARGETS \${PROJECT_NAME}
    RUNTIME DESTINATION \${CMAKE_INSTALL_BINDIR})
EOF

cat > "$tmp/cmake/CompilerWarnings.cmake" <<'EOF'
function(set_project_warnings target)
    if(NOT TARGET "${target}")
        message(FATAL_ERROR "Unknown target: ${target}")
    endif()

    if(CMAKE_C_COMPILER_ID MATCHES "Clang|GNU")
        target_compile_options("${target}" PRIVATE
            -Wall -Wextra -Wpedantic -Wformat=2 -Wshadow
            -Wstrict-prototypes -Wmissing-prototypes)
    elseif(MSVC)
        target_compile_options("${target}" PRIVATE /W4)
    endif()
endfunction()
EOF

cat > "$tmp/src/main.c" <<EOF
#include <string.h>

#include "$name/app.h"

int main(
	int argc,
	char *argv[]
) {
	if (argc > 1 && strcmp(argv[1], "--help") == 0) {
		app_print_help(argv[0]);
		return 0;
	}

	if (argc > 1 && strcmp(argv[1], "--version") == 0) {
		app_print_version();
		return 0;
	}

	app_run();
	return 0;
}
EOF

cat > "$tmp/src/app.c" <<EOF
#include <stdio.h>

#include "$name/app.h"
#include "$name/version.h"

void app_print_help(
	const char *program_name
) {
	printf("Usage: %s [--help] [--version]\n", program_name);
	puts("A starting point for a maintainable C application.");
}

void app_print_version(
	void
) {
	puts(PROJECT_VERSION_STRING);
}

void app_run(
	void
) {
	puts("Application is running.");
}
EOF

cat > "$tmp/include/$name/app.h" <<EOF
#ifndef $guard
#define $guard

void app_print_help(
	const char *program_name
);

void app_print_version(
	void
);

void app_run(
	void
);

#endif /* $guard */
EOF

cat > "$tmp/include/$name/version.h" <<EOF
#ifndef ${upper}_VERSION_H
#define ${upper}_VERSION_H

#define PROJECT_VERSION "0.1.0"
#define PROJECT_VERSION_STRING "$name " PROJECT_VERSION

#endif /* ${upper}_VERSION_H */
EOF

cat > "$tmp/tests/CMakeLists.txt" <<EOF
add_test(NAME application_help
    COMMAND \$<TARGET_FILE:$name> --help)
set_tests_properties(application_help PROPERTIES
    PASS_REGULAR_EXPRESSION "Usage:")

add_test(NAME application_version
    COMMAND \$<TARGET_FILE:$name> --version)
set_tests_properties(application_version PROPERTIES
    PASS_REGULAR_EXPRESSION "$name 0[.]1[.]0")
EOF

cat > "$tmp/CMakePresets.json" <<EOF
{
  "version": 6,
  "cmakeMinimumRequired": { "major": 3, "minor": 25, "patch": 0 },
  "configurePresets": [
    {
      "name": "debug",
      "generator": "Ninja",
      "binaryDir": "\${sourceDir}/build/debug",
      "cacheVariables": {
        "CMAKE_C_COMPILER": "$compiler_path",
        "CMAKE_BUILD_TYPE": "Debug",
        "CMAKE_EXPORT_COMPILE_COMMANDS": "ON",
        "BUILD_TESTING": "$tests"
      }
    },
    {
      "name": "release",
      "generator": "Ninja",
      "binaryDir": "\${sourceDir}/build/release",
      "cacheVariables": {
        "CMAKE_C_COMPILER": "$compiler_path",
        "CMAKE_BUILD_TYPE": "Release",
        "CMAKE_EXPORT_COMPILE_COMMANDS": "ON",
        "BUILD_TESTING": "$tests"
      }
    },
    {
      "name": "relwithdebinfo",
      "generator": "Ninja",
      "binaryDir": "\${sourceDir}/build/relwithdebinfo",
      "cacheVariables": {
        "CMAKE_C_COMPILER": "$compiler_path",
        "CMAKE_BUILD_TYPE": "RelWithDebInfo",
        "CMAKE_EXPORT_COMPILE_COMMANDS": "ON",
        "BUILD_TESTING": "$tests"
      }
    },
    {
      "name": "asan",
      "displayName": "Debug with AddressSanitizer and UBSan",
      "inherits": "debug",
      "binaryDir": "\${sourceDir}/build/asan",
      "cacheVariables": {
        "ENABLE_SANITIZERS": "ON"
      }
    }
  ],
  "buildPresets": [
    { "name": "debug", "configurePreset": "debug" },
    { "name": "release", "configurePreset": "release" },
    { "name": "relwithdebinfo", "configurePreset": "relwithdebinfo" },
    { "name": "asan", "configurePreset": "asan" }
  ],
  "testPresets": [
    { "name": "debug", "configurePreset": "debug",
      "output": { "outputOnFailure": true } },
    { "name": "release", "configurePreset": "release",
      "output": { "outputOnFailure": true } },
    { "name": "relwithdebinfo", "configurePreset": "relwithdebinfo",
      "output": { "outputOnFailure": true } },
    { "name": "asan", "configurePreset": "asan",
      "output": { "outputOnFailure": true } }
  ]
}
EOF

cat > "$tmp/.clangd" <<'EOF'
CompileFlags:
  CompilationDatabase: build/debug
EOF

cat > "$tmp/.clang-format" <<'EOF'
---
BasedOnStyle: LLVM

# Indentation
UseTab: Always
TabWidth: 4
IndentWidth: 4

# Braces
BreakBeforeBraces: Attach

# Pointer alignment
PointerAlignment: Right

# Function declaration and definition
AllowShortFunctionsOnASingleLine: None
AllowShortIfStatementsOnASingleLine: Never
AllowShortLoopsOnASingleLine: false

# Function parameters
PackParameters:
  BinPack: AlwaysOnePerLine
# Function arguments
PackArguments:
  BinPack: BinPack

# Closing parenthesis
AlignAfterOpenBracket: BlockIndent

# Function parameter line breaks
BreakFunctionDefinitionParameters: true
BreakFunctionDeclarationParameters: true

# Include sorting
SortIncludes:
  Enabled: false
IncludeBlocks: Preserve
EOF

cat > "$tmp/.clang-tidy" <<'EOF'
Checks: >
  -*,
  clang-analyzer-core.*,
  clang-analyzer-deadcode.*,
  bugprone-*
WarningsAsErrors: ''
HeaderFilterRegex: '(^|/)(src|include)/'
FormatStyle: file
EOF

cat > "$tmp/.editorconfig" <<'EOF'
root = true

[*]
charset = utf-8
end_of_line = lf
insert_final_newline = true
trim_trailing_whitespace = true

[*.{c,h}]
indent_style = tab

[{*.json,*.cmake,CMakeLists.txt,*.sh,*.md,.clang-format,.clang-tidy,.clangd}]
indent_style = space
indent_size = 4

[*.md]
trim_trailing_whitespace = false
EOF

cat > "$tmp/.gitignore" <<'EOF'
/build/
/out/
compile_commands.json
CMakeUserPresets.json
*.o
*.a
*.so
*.dylib
*.dll
*.exe
*.gcda
*.gcno
*.profraw
*.profdata
.DS_Store
EOF

cat > "$tmp/.gitattributes" <<'EOF'
* text=auto
*.c text eol=lf
*.h text eol=lf
*.cmake text eol=lf
CMakeLists.txt text eol=lf
*.json text eol=lf
*.sh text eol=lf
EOF

cat > "$tmp/.vscode/settings.json" <<'EOF'
{
    "C_Cpp.intelliSenseEngine": "disabled",
    "clangd.arguments": ["--header-insertion=never",
        "--background-index", "--clang-tidy"],
    "cmake.configureOnOpen": true,
    "cmake.configurePreset": "debug",
    "cmake.buildPreset": "debug",
    "files.associations": {"*.h": "c"},
    "[c]": {
        "editor.defaultFormatter": "llvm-vs-code-extensions.vscode-clangd",
        "editor.formatOnSave": true,
        "editor.insertSpaces": false,
        "editor.detectIndentation": false
    }
}
EOF

cat > "$tmp/.vscode/extensions.json" <<'EOF'
{
    "recommendations": [
        "llvm-vs-code-extensions.vscode-clangd",
        "ms-vscode.cmake-tools",
        "vadimcn.vscode-lldb"
    ]
}
EOF

cat > "$tmp/.vscode/launch.json" <<'EOF'
{
    "version": "0.2.0",
    "configurations": [
        {
            "name": "Debug (CMake target)",
            "type": "lldb",
            "request": "launch",
            "program": "${command:cmake.launchTargetPath}",
            "args": [],
            "cwd": "${workspaceFolder}",
            "preLaunchTask": "CMake: build"
        }
    ]
}
EOF

if [[ "$tests" == "ON" ]]; then
    readme_title="A maintainable C application scaffold using CMake, Ninja and CTest."
    readme_build_heading="## Configure, build and test"
    readme_ctest_debug=$'\nctest --preset debug'
    readme_ctest_release=$'\nctest --preset release'
    readme_ctest_asan=$'\nctest --preset asan'
    readme_tests_body=$'CTest smoke tests need no third-party test framework. Add test targets and\n`add_test()` declarations under `tests/` as the project grows. When adding\nstandalone test executables, link `project_sanitizers` alongside\n`'"${name}"$'::core` so sanitizer compile and link flags stay consistent.'
    readme_verify_desc="The script configures, builds and tests the debug preset, checks"
else
    readme_title="A maintainable C application scaffold using CMake and Ninja."
    readme_build_heading="## Configure and build"
    readme_ctest_debug=""
    readme_ctest_release=""
    readme_ctest_asan=""
    readme_tests_body=$'Tests were disabled at generation time (`--no-tests`, `BUILD_TESTING=OFF`).\nTo enable the CTest smoke tests, set `BUILD_TESTING` to `ON` in the configure\npresets in `CMakePresets.json` (`debug`, `release`, `relwithdebinfo`; `asan`\ninherits `debug`), then reconfigure. When adding standalone test executables,\nlink `project_sanitizers` alongside `'"${name}"$'::core` so sanitizer compile\nand link flags stay consistent.'
    readme_verify_desc="The script configures and builds the debug preset (tests disabled), checks"
fi

cat > "$tmp/README.md" <<EOF
# $name

$readme_title

## Requirements

- CMake 3.25+
- Ninja
- $compiler_command

The project uses $compiler.
Its absolute path is recorded in CMakePresets.json.

$readme_build_heading

\`\`\`sh
cmake --preset debug
cmake --build --preset debug$readme_ctest_debug
\`\`\`

Release:

\`\`\`sh
cmake --preset release
cmake --build --preset release$readme_ctest_release
\`\`\`

Run:

\`\`\`sh
./build/debug/$name --help
./build/debug/$name --version
\`\`\`

## Compiler

This project was generated with $compiler.
The compiler's absolute path is explicitly configured in CMakePresets.json.

To switch compilers, update CMAKE_C_COMPILER in all configure presets
and remove the corresponding build directories before reconfiguring.

CMake caches the compiler per build directory. For example, to reconfigure
the debug and asan presets:

\`\`\`sh
rm -rf build/debug build/asan
\`\`\`

## C standard

Generated with C$standard. To switch to C17 or C23, update
\`CMAKE_C_STANDARD\` and \`target_compile_features\` in \`CMakeLists.txt\`.

## Tests

$readme_tests_body

## Formatting and static analysis

Run the verification script:

\`\`\`sh
./scripts/verify.sh
\`\`\`

$readme_verify_desc
code formatting, and runs static analysis when clang-tidy is available.

Required developer tool: clang-format-23.
Optional developer tool: clang-tidy-23.

The \`.clangd\` file points clangd at \`build/debug\`'s compilation database.

## Sanitizers

Uses the dedicated \`asan\` preset (\`build/asan\`) with \`project_sanitizers\`:

\`\`\`sh
cmake --preset asan
cmake --build --preset asan$readme_ctest_asan
\`\`\`

## Install

\`\`\`sh
cmake --install build/release --prefix "\$HOME/.local"
\`\`\`

## Layout

- \`src/\` — application entry point and implementation
- \`include/$name/\` — project headers
- \`cmake/\` — CMake modules
- \`tests/\` — CTest integration
- \`scripts/\` — developer utilities

## Author

Created by [Wen Mai](https://blog.quadswell.com/), author of
[Structural Echoes](https://blog.quadswell.com/).
EOF

cat > "$tmp/scripts/verify.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail

root="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$root"

CLANG_FORMAT="${CLANG_FORMAT:-clang-format-23}"
CLANG_TIDY="${CLANG_TIDY:-clang-tidy-23}"

# Required tools
for tool in cmake ninja "$CLANG_FORMAT"; do
    command -v "$tool" >/dev/null 2>&1 || {
        printf 'Required tool missing: %s\n' "$tool" >&2
        exit 1
    }
done

# Configure, build and test
cmake --preset debug
cmake --build --preset debug

# Detect the compiler selected by CMake
cache_file="build/debug/CMakeCache.txt"

[[ -f "$cache_file" ]] || {
    printf 'CMake cache not found: %s\n' "$cache_file" >&2
    exit 1
}

# Run tests when enabled
if grep -q '^BUILD_TESTING:BOOL=ON$' "$cache_file"; then
    ctest --preset debug
else
    printf '\nSkipping tests: BUILD_TESTING is OFF.\n'
fi

compiler="$(
    sed -n 's/^CMAKE_C_COMPILER:[^=]*=//p' "$cache_file"
)"

[[ -n "$compiler" ]] || {
    printf 'CMAKE_C_COMPILER not found in CMake cache.\n' >&2
    exit 1
}

[[ -x "$compiler" ]] || {
    printf 'Configured compiler is not executable: %s\n' "$compiler" >&2
    exit 1
}

compiler_info="$("$compiler" --version 2>&1)" || {
    printf 'Failed to query compiler version: %s\n' "$compiler" >&2
    exit 1
}

compiler_version="${compiler_info%%$'\n'*}"

printf '\nCompiler:\n'
printf '  %s\n' "$compiler"
printf '  %s\n\n' "$compiler_version"

# Check formatting
mapfile -t files < <(
    find src include -type f \( -name '*.c' -o -name '*.h' \)
)

if ((${#files[@]} > 0)); then
    "$CLANG_FORMAT" --dry-run --Werror "${files[@]}"
fi

# Run static analysis when clang-tidy is available
if command -v "$CLANG_TIDY" >/dev/null 2>&1; then
    mapfile -t files < <(
        find src -type f -name '*.c'
    )

    if ((${#files[@]} > 0)); then
        "$CLANG_TIDY" -p build/debug "${files[@]}"
    fi
else
    printf '\nSkipping static analysis: %s not found.\n' "$CLANG_TIDY"
fi

echo "Verification passed."
EOF

chmod +x "$tmp/scripts/verify.sh"

# Publish only after all generated files are complete.
mv -Tn -- "$tmp" "$dest"
[[ ! -e "$tmp" && ! -L "$tmp" ]] ||
    die "Destination appeared during project creation: $dest"
tmp=""

printf '\nCreated project: %s\n\n' "$dest"
printf 'Next steps:\n  cd %q\n  cmake --preset debug\n  cmake --build --preset debug\n' "$dest"

if [[ "$tests" == "ON" ]]; then
    printf '  ctest --preset debug\n'
fi

printf '\nCompiler:\n'
printf '  [selected] %s: %s\n' "$compiler_command" "$compiler_path"

printf '\nBuild tools:\n'
printf '  [required] cmake: %s\n' "$cmake_path"
printf '  [required] ninja: %s\n' "$ninja_path"

printf '\nDeveloper tools:\n'

report_tool() {
    local tool="$1"
    local requirement="$2"
    local path

    if path="$(command -v "$tool" 2>/dev/null)"; then
        printf '  [%s/found] %s: %s\n' "$requirement" "$tool" "$path"
    else
        printf '  [%s/missing] %s\n' "$requirement" "$tool"
    fi
}

report_tool clangd-23 optional
report_tool clang-format-23 required
report_tool clang-tidy-23 optional
report_tool lldb optional