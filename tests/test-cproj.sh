#!/usr/bin/env bash

set -Eeuo pipefail

ROOT_DIR="$(
    CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." &&
    pwd -P
)"

CPROJ_SCRIPT="$ROOT_DIR/cproj.sh"

source "$ROOT_DIR/tests/lib/test-helpers.sh"

[[ -f "$CPROJ_SCRIPT" ]] || {
    printf 'Generator not found: %s\n' "$CPROJ_SCRIPT" >&2
    exit 1
}

test_init
trap test_cleanup EXIT

printf 'cproj test suite\n\n'

# --------------------------------------------------
# CLI
# --------------------------------------------------

printf '[CLI]\n'

test_help() {
    run_cproj "$TEST_ROOT" --help
    assert_success &&
        assert_contains "Simple C Project Generator" &&
        assert_contains "--standard N"
}

test_version() {
    run_cproj "$TEST_ROOT" --version
    assert_success &&
        assert_equals "cproj 2.3.0" "$TEST_OUTPUT"
}

test_unknown_option() {
    run_cproj "$TEST_ROOT" --unknown
    assert_failure &&
        assert_contains "Unknown option: --unknown"
}

run_test "--help" test_help
run_test "--version" test_version
run_test "unknown option" test_unknown_option

# --------------------------------------------------
# Argument validation
# --------------------------------------------------

printf '\n[Argument validation]\n'

test_missing_name() {
    run_cproj "$TEST_ROOT" --name
    assert_failure &&
        assert_contains "Missing value for --name"
}

test_empty_name() {
    run_cproj "$TEST_ROOT" --name ""
    assert_failure &&
        assert_contains "Project name must not be empty."
}

test_option_as_name() {
    run_cproj "$TEST_ROOT" --name --no-tests
    assert_failure &&
        assert_contains "Missing value for --name"
}

test_invalid_name() {
    run_cproj "$TEST_ROOT" --name "123project"
    assert_failure &&
        assert_contains "Invalid project name."
}

test_missing_dir() {
    run_cproj "$TEST_ROOT" --dir
    assert_failure &&
        assert_contains "Missing value for --dir"
}

test_empty_dir() {
    run_cproj "$TEST_ROOT" --dir ""
    assert_failure &&
        assert_contains "Output directory must not be empty."
}

test_invalid_standard() {
    run_cproj "$TEST_ROOT" --standard 99
    assert_failure &&
        assert_contains "C standard must be 17 or 23."
}

test_invalid_compiler() {
    run_cproj "$TEST_ROOT" --compiler msvc
    assert_failure &&
        assert_contains "Unsupported compiler: msvc"
}

run_test "missing --name value" test_missing_name
run_test "empty project name" test_empty_name
run_test "option used as --name value" test_option_as_name
run_test "invalid project name" test_invalid_name
run_test "missing --dir value" test_missing_dir
run_test "empty output directory" test_empty_dir
run_test "invalid C standard" test_invalid_standard
run_test "unsupported compiler" test_invalid_compiler

# --------------------------------------------------
# Project naming and directory handling
# --------------------------------------------------

printf '\n[Project naming and directories]\n'

# Successful generation tests require the default toolchain.
for tool in clang-23 cmake ninja; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        printf 'Required test tool not found: %s\n' "$tool" >&2
        exit 2
    fi
done

test_explicit_name() {
    local work="$TEST_ROOT/explicit-name"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        assert_dir_exists "$work/alpha" &&
        assert_file_exists "$work/alpha/CMakeLists.txt" &&
        assert_file_exists "$work/alpha/include/alpha/app.h" &&
        grep -Fq 'project(alpha VERSION' "$work/alpha/CMakeLists.txt"
}

test_dir_derived_name() {
    local work="$TEST_ROOT/derived-name"
    local dest="$work/output/beta"

    mkdir -p "$work"

    run_cproj "$work" --dir "$dest"

    assert_success &&
        assert_dir_exists "$dest" &&
        assert_file_exists "$dest/include/beta/app.h" &&
        grep -Fq 'project(beta VERSION' "$dest/CMakeLists.txt"
}

test_name_overrides_dir() {
    local work="$TEST_ROOT/name-overrides-dir"
    local dest="$work/output/beta"

    mkdir -p "$work"

    run_cproj "$work" \
        --name alpha \
        --dir "$dest"

    assert_success &&
        assert_dir_exists "$dest" &&
        assert_file_exists "$dest/include/alpha/app.h" &&
        assert_file_not_exists "$dest/include/beta/app.h" &&
        grep -Fq 'project(alpha VERSION' "$dest/CMakeLists.txt"
}

test_automatic_numbering() {
    local work="$TEST_ROOT/automatic-numbering"

    mkdir -p "$work/my_c_proj_0"

    run_cproj "$work"

    assert_success &&
        assert_dir_exists "$work/my_c_proj_1" &&
        assert_file_exists "$work/my_c_proj_1/CMakeLists.txt"
}

test_automatic_numbering_skips_symlink() {
    local work="$TEST_ROOT/numbering-symlink"

    mkdir -p "$work/my_c_proj_0" "$work/link-target"
    ln -s "$work/link-target" "$work/my_c_proj_1"

    run_cproj "$work"

    assert_success &&
        assert_dir_exists "$work/my_c_proj_2" &&
        [[ -L "$work/my_c_proj_1" ]]
}

test_absolute_path() {
    local work="$TEST_ROOT/absolute-path"
    local dest="$TEST_ROOT/absolute_output"

    mkdir -p "$work"

    run_cproj "$work" --dir "$dest"

    assert_success &&
        assert_dir_exists "$dest" &&
        assert_file_exists "$dest/CMakeLists.txt"
}

test_relative_path() {
    local work="$TEST_ROOT/relative-path"
    local dest="$work/output/gamma"

    mkdir -p "$work"

    run_cproj "$work" --dir "output/gamma"

    assert_success &&
        assert_dir_exists "$dest" &&
        assert_file_exists "$dest/include/gamma/app.h"
}

test_existing_destination() {
    local work="$TEST_ROOT/existing-destination"
    local dest="$work/alpha"

    mkdir -p "$dest"
    printf 'original content\n' > "$dest/marker.txt"

    run_cproj "$work" --name alpha

    assert_failure &&
        assert_contains "Destination already exists:" &&
        assert_file_exists "$dest/marker.txt" &&
        assert_equals \
            "original content" \
            "$(cat "$dest/marker.txt")"
}

test_symlink_destination() {
    local work="$TEST_ROOT/symlink-destination"
    local target="$work/target"
    local dest="$work/alpha"

    mkdir -p "$target"
    printf 'original content\n' > "$target/marker.txt"
    ln -s "$target" "$dest"

    run_cproj "$work" --name alpha

    assert_failure &&
        assert_contains "Destination already exists:" &&
        [[ -L "$dest" ]] &&
        assert_file_exists "$target/marker.txt" &&
        assert_equals \
            "original content" \
            "$(cat "$target/marker.txt")"
}

test_invalid_derived_name() {
    local work="$TEST_ROOT/invalid-derived-name"
    local dest="$work/output/123beta"

    mkdir -p "$work"

    run_cproj "$work" --dir "$dest"

    assert_failure &&
        assert_contains "Invalid project name derived from directory"
}

run_test "explicit project name" test_explicit_name
run_test "directory-derived project name" test_dir_derived_name
run_test "explicit name overrides directory basename" test_name_overrides_dir
run_test "automatic numbering" test_automatic_numbering
run_test "automatic numbering skips symlinks" test_automatic_numbering_skips_symlink
run_test "absolute output path" test_absolute_path
run_test "relative output path" test_relative_path
run_test "existing destination is preserved" test_existing_destination
run_test "symbolic-link destination is preserved" test_symlink_destination
run_test "invalid directory-derived name" test_invalid_derived_name

# --------------------------------------------------
# Generated project structure
# --------------------------------------------------

printf '\n[Generated project structure]\n'

test_generated_project_structure() {
    local work="$TEST_ROOT/generated-structure"
    local dest="$work/my_c_proj_0"

    local -a expected_dirs=(
        "cmake"
        "include"
        "include/my_c_proj_0"
        "src"
        "tests"
        "scripts"
        ".vscode"
    )

    local -a expected_files=(
        "CMakeLists.txt"
        "CMakePresets.json"
        ".clangd"
        ".clang-format"
        ".clang-tidy"
        ".editorconfig"
        ".gitattributes"
        ".gitignore"
        "README.md"
        "cmake/CompilerWarnings.cmake"
        "include/my_c_proj_0/app.h"
        "include/my_c_proj_0/version.h"
        "src/main.c"
        "src/app.c"
        "tests/CMakeLists.txt"
        "scripts/verify.sh"
        ".vscode/settings.json"
        ".vscode/extensions.json"
        ".vscode/launch.json"
    )

    mkdir -p "$work"

    run_cproj "$work"

    assert_success || return 1

    local path

    for path in "${expected_dirs[@]}"; do
        if [[ ! -d "$dest/$path" ]]; then
            printf 'Expected directory to exist: %s\n' "$path" >&2
            return 1
        fi
    done

    for path in "${expected_files[@]}"; do
        if [[ ! -f "$dest/$path" ]]; then
            printf 'Expected file to exist: %s\n' "$path" >&2
            return 1
        fi
    done
}

run_test "default generated project structure" \
    test_generated_project_structure

# --------------------------------------------------
# Generated CMake configuration
# --------------------------------------------------

printf '\n[Generated CMake configuration]\n'

test_cmake_default_configuration() {
    local work="$TEST_ROOT/cmake-default"
    local dest="$work/my_c_proj_0"
    local file="$dest/CMakeLists.txt"

    mkdir -p "$work"

    run_cproj "$work"

    assert_success &&
        grep -Fq 'project(my_c_proj_0 VERSION' "$file" &&
        grep -Fq 'CMAKE_C_STANDARD 23' "$file" &&
        grep -Fq 'CMAKE_C_STANDARD_REQUIRED ON' "$file" &&
        grep -Fq 'include(CTest)' "$file" &&
        grep -Fq 'include(CompilerWarnings)' "$file" &&
        grep -Fq 'add_library(${PROJECT_NAME}_core STATIC src/app.c)' "$file" &&
        grep -Fq 'add_executable(${PROJECT_NAME} src/main.c)' "$file" &&
        grep -Fq 'if(BUILD_TESTING)' "$file" &&
        grep -Fq 'add_subdirectory(tests)' "$file"
}

test_cmake_c17_configuration() {
    local work="$TEST_ROOT/cmake-c17"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha --standard 17

    assert_success &&
        grep -Fq 'C_STANDARD 17' "$dest/CMakeLists.txt" &&
        grep -Fq 'CMAKE_C_STANDARD 17' "$dest/CMakeLists.txt"
}

test_cmake_tests_disabled() {
    local work="$TEST_ROOT/cmake-no-tests"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha --no-tests

    assert_success &&
        assert_dir_exists "$dest/tests" &&
        assert_file_exists "$dest/tests/CMakeLists.txt" &&
        grep -Fq 'if(BUILD_TESTING)' "$dest/CMakeLists.txt" &&
        grep -Fq '"BUILD_TESTING": "OFF"' "$dest/CMakePresets.json" &&
        grep -Fq 'Tests were disabled at generation time' "$dest/README.md" &&
        grep -Fq 'BUILD_TESTING=OFF' "$dest/README.md"
}

run_test "default CMake configuration" \
    test_cmake_default_configuration

run_test "C17 CMake configuration" \
    test_cmake_c17_configuration

run_test "tests-disabled CMake configuration" \
    test_cmake_tests_disabled

# --------------------------------------------------
# Generated CMake presets
# --------------------------------------------------

printf '\n[Generated CMake presets]\n'

test_cmake_presets_version() {
    local work="$TEST_ROOT/presets-version"
    local dest="$work/alpha"
    local file="$dest/CMakePresets.json"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq '"version": 6' "$file" &&
        grep -Fq '"major": 3, "minor": 25, "patch": 0' "$file"
}

test_cmake_configure_presets() {
    local work="$TEST_ROOT/configure-presets"
    local dest="$work/alpha"
    local file="$dest/CMakePresets.json"

    local -a presets=(
        debug
        release
        relwithdebinfo
        asan
    )

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    local preset

    for preset in "${presets[@]}"; do
        grep -Fq "\"name\": \"$preset\"" "$file" || {
            printf 'Missing configure preset: %s\n' "$preset" >&2
            return 1
        }

        grep -Fq "\"binaryDir\": \"\${sourceDir}/build/$preset\"" "$file" || {
            printf 'Incorrect binary directory for preset: %s\n' "$preset" >&2
            return 1
        }

        grep -Fq "\"configurePreset\": \"$preset\"" "$file" || {
            printf 'Missing build/test preset reference: %s\n' "$preset" >&2
            return 1
        }
    done

    grep -Fq '"generator": "Ninja"' "$file" &&
        grep -Fq '"CMAKE_C_COMPILER": "/usr/bin/clang-23"' "$file"
}

test_cmake_build_and_test_presets() {
    local work="$TEST_ROOT/build-test-presets"
    local dest="$work/alpha"
    local file="$dest/CMakePresets.json"

    local -a presets=(
        debug
        release
        relwithdebinfo
        asan
    )

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    local preset

    for preset in "${presets[@]}"; do
        grep -Fq "\"name\": \"$preset\", \"configurePreset\": \"$preset\"" "$file" || {
            printf 'Missing build or test preset: %s\n' "$preset" >&2
            return 1
        }
    done

    # Four build presets and four test presets are expected.
    local build_count
    local test_count

    build_count="$(sed -n '/"buildPresets": \[/,/"testPresets": \[/p' "$file" |
        grep -c '"name":' || true)"

    test_count="$(sed -n '/"testPresets": \[/,$p' "$file" |
        grep -c '"name":' || true)"

    assert_equals "4" "$build_count" &&
        assert_equals "4" "$test_count" &&
        grep -Fq '"outputOnFailure": true' "$file"
}

test_cmake_asan_inheritance() {
    local work="$TEST_ROOT/asan-inheritance"
    local dest="$work/alpha"
    local file="$dest/CMakePresets.json"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq '"name": "asan"' "$file" &&
        grep -Fq '"inherits": "debug"' "$file" &&
        grep -Fq '"ENABLE_SANITIZERS": "ON"' "$file" &&
        grep -Fq '"binaryDir": "${sourceDir}/build/asan"' "$file"
}

run_test "CMake presets version" \
    test_cmake_presets_version

run_test "CMake configure presets" \
    test_cmake_configure_presets

run_test "CMake build and test presets" \
    test_cmake_build_and_test_presets

run_test "ASan preset inheritance" \
    test_cmake_asan_inheritance

# --------------------------------------------------
# Generated LLVM tool configuration
# --------------------------------------------------

printf '\n[Generated LLVM tool configuration]\n'

test_clang_format_configuration() {
    local work="$TEST_ROOT/clang-format"
    local dest="$work/alpha"
    local file="$dest/.clang-format"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq 'BasedOnStyle: LLVM' "$file" &&
        grep -Fq 'UseTab: Always' "$file" &&
        grep -Fq 'BreakBeforeBraces: Attach' "$file" &&
        grep -Fq 'PointerAlignment: Right' "$file" &&
        grep -Fq 'AllowShortFunctionsOnASingleLine: None' "$file" &&
        grep -Fq 'AllowShortIfStatementsOnASingleLine: Never' "$file" &&
        grep -Fq 'AllowShortLoopsOnASingleLine: false' "$file" &&
        grep -Fq 'BinPack: AlwaysOnePerLine' "$file" &&
        grep -Fq 'BinPack: BinPack' "$file" &&
        grep -Fq 'AlignAfterOpenBracket: BlockIndent' "$file" &&
        grep -Fq 'BreakFunctionDefinitionParameters: true' "$file" &&
        grep -Fq 'BreakFunctionDeclarationParameters: true' "$file" &&
        grep -Fq 'Enabled: false' "$file" &&
        grep -Fq 'IncludeBlocks: Preserve' "$file"
}

test_clangd_configuration() {
    local work="$TEST_ROOT/clangd"
    local dest="$work/alpha"
    local file="$dest/.clangd"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq 'CompileFlags:' "$file" &&
        grep -Fq 'CompilationDatabase: build/debug' "$file"
}

test_clang_tidy_configuration() {
    local work="$TEST_ROOT/clang-tidy"
    local dest="$work/alpha"
    local file="$dest/.clang-tidy"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq 'clang-analyzer-core.*' "$file" &&
        grep -Fq 'clang-analyzer-deadcode.*' "$file" &&
        grep -Fq 'bugprone-*' "$file" &&
        grep -Fq "WarningsAsErrors: ''" "$file" &&
        grep -Fq "HeaderFilterRegex: '(^|/)(src|include)/'" "$file" &&
        grep -Fq 'FormatStyle: file' "$file"
}

run_test "clang-format configuration" \
    test_clang_format_configuration

run_test "clangd configuration" \
    test_clangd_configuration

run_test "clang-tidy configuration" \
    test_clang_tidy_configuration

# --------------------------------------------------
# Generated editor and metadata configuration
# --------------------------------------------------

printf '\n[Generated editor and metadata configuration]\n'

test_editorconfig() {
    local work="$TEST_ROOT/editorconfig"
    local dest="$work/alpha"
    local file="$dest/.editorconfig"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq 'root = true' "$file" &&
        grep -Fq 'charset = utf-8' "$file" &&
        grep -Fq 'end_of_line = lf' "$file" &&
        grep -Fq 'insert_final_newline = true' "$file" &&
        grep -Fq 'trim_trailing_whitespace = true' "$file" &&
        grep -Fq '[*.{c,h}]' "$file" &&
        grep -Fq 'indent_style = tab' "$file" &&
        grep -Fq '[*.md]' "$file" &&
        grep -Fq 'trim_trailing_whitespace = false' "$file"
}

test_gitignore() {
    local work="$TEST_ROOT/gitignore"
    local dest="$work/alpha"
    local file="$dest/.gitignore"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fxq '/build/' "$file" &&
        grep -Fxq '/out/' "$file" &&
        grep -Fxq 'compile_commands.json' "$file" &&
        grep -Fxq 'CMakeUserPresets.json' "$file" &&
        grep -Fxq '*.o' "$file" &&
        grep -Fxq '*.a' "$file" &&
        grep -Fxq '*.so' "$file" &&
        grep -Fxq '*.exe' "$file" &&
        grep -Fxq '.DS_Store' "$file"
}

test_gitattributes() {
    local work="$TEST_ROOT/gitattributes"
    local dest="$work/alpha"
    local file="$dest/.gitattributes"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fxq '* text=auto' "$file" &&
        grep -Fxq '*.c text eol=lf' "$file" &&
        grep -Fxq '*.h text eol=lf' "$file" &&
        grep -Fxq '*.cmake text eol=lf' "$file" &&
        grep -Fxq 'CMakeLists.txt text eol=lf' "$file" &&
        grep -Fxq '*.json text eol=lf' "$file" &&
        grep -Fxq '*.sh text eol=lf' "$file"
}

test_vscode_settings() {
    local work="$TEST_ROOT/vscode-settings"
    local dest="$work/alpha"
    local file="$dest/.vscode/settings.json"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq '"C_Cpp.intelliSenseEngine": "disabled"' "$file" &&
        grep -Fq '"clangd.arguments"' "$file" &&
        grep -Fq '"--header-insertion=never"' "$file" &&
        grep -Fq '"--background-index"' "$file" &&
        grep -Fq '"--clang-tidy"' "$file" &&
        grep -Fq '"cmake.configureOnOpen": true' "$file" &&
        grep -Fq '"cmake.configurePreset": "debug"' "$file" &&
        grep -Fq '"cmake.buildPreset": "debug"' "$file" &&
        grep -Fq '"editor.defaultFormatter": "llvm-vs-code-extensions.vscode-clangd"' "$file" &&
        grep -Fq '"editor.formatOnSave": true' "$file" &&
        grep -Fq '"editor.insertSpaces": false' "$file" &&
        grep -Fq '"editor.detectIndentation": false' "$file"
}

test_vscode_extensions() {
    local work="$TEST_ROOT/vscode-extensions"
    local dest="$work/alpha"
    local file="$dest/.vscode/extensions.json"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq '"llvm-vs-code-extensions.vscode-clangd"' "$file" &&
        grep -Fq '"ms-vscode.cmake-tools"' "$file" &&
        grep -Fq '"vadimcn.vscode-lldb"' "$file"
}

test_vscode_launch() {
    local work="$TEST_ROOT/vscode-launch"
    local dest="$work/alpha"
    local file="$dest/.vscode/launch.json"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success &&
        grep -Fq '"version": "0.2.0"' "$file" &&
        grep -Fq '"name": "Debug (CMake target)"' "$file" &&
        grep -Fq '"type": "lldb"' "$file" &&
        grep -Fq '"request": "launch"' "$file" &&
        grep -Fq '"program": "${command:cmake.launchTargetPath}"' "$file" &&
        grep -Fq '"cwd": "${workspaceFolder}"' "$file" &&
        grep -Fq '"preLaunchTask": "CMake: build"' "$file"
}

run_test ".editorconfig configuration" test_editorconfig
run_test ".gitignore configuration" test_gitignore
run_test ".gitattributes configuration" test_gitattributes
run_test "VS Code settings" test_vscode_settings
run_test "VS Code extension recommendations" test_vscode_extensions
run_test "VS Code LLDB launch configuration" test_vscode_launch

# --------------------------------------------------
# Generated README
# --------------------------------------------------

printf '\n[Generated README]\n'

test_readme_default() {
    local work="$TEST_ROOT/readme-default"
    local dest="$work/my_app"
    local file="$dest/README.md"

    mkdir -p "$work"

    run_cproj "$work" --name my_app

    assert_success &&
        grep -Fxq '# my_app' "$file" &&
        grep -Fq 'A maintainable C application scaffold using CMake, Ninja and CTest.' "$file" &&
        grep -Fq 'CMake 3.25+' "$file" &&
        grep -Fq 'Ninja' "$file" &&
        grep -Fq 'clang-23' "$file" &&
        grep -Fq 'cmake --preset debug' "$file" &&
        grep -Fq 'cmake --build --preset debug' "$file" &&
        grep -Fq 'ctest --preset debug' "$file" &&
        grep -Fq './build/debug/my_app --help' "$file" &&
        grep -Fq './build/debug/my_app --version' "$file" &&
        grep -Fq 'Generated with C23.' "$file" &&
        grep -Fq 'my_app::core' "$file" &&
        grep -Fq './scripts/verify.sh' "$file" &&
        grep -Fq 'clang-format-23' "$file" &&
        grep -Fq 'clang-tidy-23' "$file" &&
        grep -Fq 'cmake --preset asan' "$file" &&
        grep -Fq 'cmake --install build/release' "$file" &&
        grep -Fq 'include/my_app/' "$file" &&
        grep -Fq 'Created by [Wen Mai]' "$file"
}

test_readme_c17() {
    local work="$TEST_ROOT/readme-c17"
    local dest="$work/alpha"
    local file="$dest/README.md"

    mkdir -p "$work"

    run_cproj "$work" --name alpha --standard 17

    assert_success &&
        grep -Fq 'Generated with C17.' "$file" &&
        grep -Fq 'alpha::core' "$file" &&
        ! grep -Fq 'Generated with C23.' "$file"
}

test_readme_gcc() {
    local work="$TEST_ROOT/readme-gcc"
    local dest="$work/alpha"
    local file="$dest/README.md"

    mkdir -p "$work"

    run_cproj "$work" --name alpha --compiler gcc

    assert_success &&
        grep -Fq 'The project uses gcc.' "$file" &&
        grep -Fq 'This project was generated with gcc.' "$file" &&
        grep -Fq 'gcc' "$file" &&
        ! grep -Fq 'The project uses clang.' "$file"
}

test_readme_tests_disabled() {
    local work="$TEST_ROOT/readme-no-tests"
    local dest="$work/alpha"
    local file="$dest/README.md"

    mkdir -p "$work"

    run_cproj "$work" --name alpha --no-tests

    assert_success &&
        grep -Fq 'Tests were disabled at generation time' "$file" &&
        grep -Fq 'BUILD_TESTING=OFF' "$file" &&
        grep -Fq 'set `BUILD_TESTING` to `ON`' "$file" &&
        grep -Fq 'project_sanitizers' "$file"
}

run_test "default README content" test_readme_default
run_test "C17 README content" test_readme_c17
run_test "GCC README content" test_readme_gcc
run_test "tests-disabled README content" test_readme_tests_disabled

# --------------------------------------------------
# Generated project integration tests
# --------------------------------------------------

printf '\n[Generated project integration tests]\n'

test_integration_clang_debug() {
    local work="$TEST_ROOT/integration-clang-debug"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    run_project_integration "$dest" debug

    assert_success || return 1

    grep -Fq 'application_help' <<< "$TEST_OUTPUT" &&
        grep -Fq 'application_version' <<< "$TEST_OUTPUT" &&
        grep -Fq '100% tests passed' <<< "$TEST_OUTPUT"
}

run_test "Clang Debug configure, build and CTest" \
    test_integration_clang_debug


test_integration_clang_release() {
    local work="$TEST_ROOT/integration-clang-release"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    run_project_integration "$dest" release

    assert_success || return 1

    grep -Fq 'application_help' <<< "$TEST_OUTPUT" &&
        grep -Fq 'application_version' <<< "$TEST_OUTPUT" &&
        grep -Fq '100% tests passed' <<< "$TEST_OUTPUT"
}

test_integration_clang_relwithdebinfo() {
    local work="$TEST_ROOT/integration-clang-relwithdebinfo"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    run_project_integration "$dest" relwithdebinfo

    assert_success || return 1

    grep -Fq 'application_help' <<< "$TEST_OUTPUT" &&
        grep -Fq 'application_version' <<< "$TEST_OUTPUT" &&
        grep -Fq '100% tests passed' <<< "$TEST_OUTPUT"
}

run_test "Clang Release configure, build and CTest" \
    test_integration_clang_release

run_test "Clang RelWithDebInfo configure, build and CTest" \
    test_integration_clang_relwithdebinfo

test_integration_clang_asan() {
    local work="$TEST_ROOT/integration-clang-asan"
    local dest="$work/alpha"
    local commands

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    run_project_integration "$dest" asan

    assert_success || return 1

    grep -Fq 'application_help' <<< "$TEST_OUTPUT" &&
        grep -Fq 'application_version' <<< "$TEST_OUTPUT" &&
        grep -Fq '100% tests passed' <<< "$TEST_OUTPUT" ||
        return 1

    # Verify that sanitizer flags are present in actual
    # compiler and linker commands.
    if ! commands="$(
        ninja -C "$dest/build/asan" -t commands 2>&1
    )"; then
        printf '%s\n' "$commands" >&2
        return 1
    fi

    grep -Fq -- '-fsanitize=address,undefined' <<< "$commands" || {
        printf 'Sanitizer flags not found in build commands.\n' >&2
        return 1
    }

    # Verify the generated executable can run.
    if ! "$dest/build/asan/alpha" --version; then
        printf 'ASan executable failed to run.\n' >&2
        return 1
    fi
}

run_test "Clang ASan/UBSan configure, build and CTest" \
    test_integration_clang_asan

test_integration_clang_c17() {
    local work="$TEST_ROOT/integration-clang-c17"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha --standard 17

    assert_success || return 1

    run_project_integration "$dest" debug

    assert_success || return 1

    grep -Fq 'application_help' <<< "$TEST_OUTPUT" &&
        grep -Fq 'application_version' <<< "$TEST_OUTPUT" &&
        grep -Fq '100% tests passed' <<< "$TEST_OUTPUT"
}

test_integration_gcc_debug() {
    local work="$TEST_ROOT/integration-gcc-debug"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha --compiler gcc

    assert_success || return 1

    run_project_integration "$dest" debug

    assert_success || return 1

    grep -Fq 'application_help' <<< "$TEST_OUTPUT" &&
        grep -Fq 'application_version' <<< "$TEST_OUTPUT" &&
        grep -Fq '100% tests passed' <<< "$TEST_OUTPUT"
}

test_integration_no_tests() {
    local work="$TEST_ROOT/integration-no-tests"
    local dest="$work/alpha"
    local output=""

    mkdir -p "$work"

    run_cproj "$work" --name alpha --no-tests

    assert_success || return 1

    run_project_build "$dest" debug

    assert_success || return 1

    # Verify CTest has no registered tests.
    if ! output="$(
        cd -- "$dest" &&
        ctest --test-dir build/debug -N 2>&1
    )"; then
        printf '%s\n' "$output" >&2
        return 1
    fi
    if ! grep -Fxq 'Total Tests: 0' <<< "$output"; then
        printf 'Unexpected CTest output:\n%s\n' "$output" >&2
        return 1
    fi

}

test_integration_verify_script() {
    local work="$TEST_ROOT/integration-verify"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    run_project_verify "$dest"

    assert_success || return 1

    grep -Fq '100% tests passed' <<< "$TEST_OUTPUT" &&
        grep -Fq 'Compiler:' <<< "$TEST_OUTPUT" &&
        grep -Fq 'Verification passed.' <<< "$TEST_OUTPUT"
}

test_integration_verify_missing_clang_format() {
    local work="$TEST_ROOT/verify-missing-clang-format"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    run_project_verify "$dest" \
        CLANG_FORMAT=cproj-test-missing-clang-format

    assert_failure || return 1

    grep -Fq \
        'Required tool missing: cproj-test-missing-clang-format' \
        <<< "$TEST_OUTPUT"
}

test_integration_verify_format_failure() {
    local work="$TEST_ROOT/verify-format-failure"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    # Create valid but intentionally misformatted C source.
    printf 'int cproj_format_probe(void){return 0;}\n' \
        > "$dest/src/format-probe.c"

    run_project_verify "$dest"

    assert_failure || return 1

    grep -Fq 'format-probe.c' <<< "$TEST_OUTPUT"
}

test_integration_verify_missing_clang_tidy() {
    local work="$TEST_ROOT/verify-missing-clang-tidy"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha

    assert_success || return 1

    run_project_verify "$dest" \
        CLANG_TIDY=cproj-test-missing-clang-tidy

    assert_success || return 1

    grep -Fq \
        'Skipping static analysis: cproj-test-missing-clang-tidy not found.' \
        <<< "$TEST_OUTPUT" &&
        grep -Fq 'Verification passed.' <<< "$TEST_OUTPUT"
}

test_integration_verify_no_tests() {
    local work="$TEST_ROOT/verify-no-tests"
    local dest="$work/alpha"

    mkdir -p "$work"

    run_cproj "$work" --name alpha --no-tests

    assert_success || return 1

    run_project_verify "$dest"

    assert_success || return 1

    grep -Fq \
        'Skipping tests: BUILD_TESTING is OFF.' \
        <<< "$TEST_OUTPUT" &&
        grep -Fq 'Verification passed.' <<< "$TEST_OUTPUT"
}

run_test "Clang C17 configure, build and CTest" \
    test_integration_clang_c17

run_test "GCC Debug configure, build and CTest" \
    test_integration_gcc_debug

run_test "No-tests project configure and build" \
    test_integration_no_tests

run_test "Generated verify.sh execution" \
    test_integration_verify_script

run_test "verify.sh fails when clang-format is missing" \
    test_integration_verify_missing_clang_format

run_test "verify.sh detects formatting errors" \
    test_integration_verify_format_failure

run_test "verify.sh skips missing clang-tidy" \
    test_integration_verify_missing_clang_tidy

run_test "verify.sh with BUILD_TESTING disabled" \
    test_integration_verify_no_tests

test_summary