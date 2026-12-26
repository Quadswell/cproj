#!/usr/bin/env bash

# Shared test helpers for cproj.

TESTS_PASSED=0
TESTS_FAILED=0
TEST_OUTPUT=""
TEST_STATUS=0

TEST_ROOT=""

test_init() {
    TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/cproj-tests.XXXXXX")"
}

test_cleanup() {
    if [[ -n "${TEST_ROOT:-}" && -d "$TEST_ROOT" ]]; then
        rm -rf -- "$TEST_ROOT"
    fi
}

run_cproj() {
    local workdir="$1"
    shift

    if TEST_OUTPUT="$(
        cd -- "$workdir" &&
        bash "$CPROJ_SCRIPT" "$@" 2>&1
    )"; then
        TEST_STATUS=0
    else
        TEST_STATUS=$?
    fi
}

assert_success() {
    if ((TEST_STATUS != 0)); then
        printf 'Expected exit code 0, got %d\n' "$TEST_STATUS" >&2
        printf '%s\n' "$TEST_OUTPUT" >&2
        return 1
    fi
}

assert_failure() {
    if ((TEST_STATUS == 0)); then
        printf 'Expected a non-zero exit code, got 0\n' >&2
        printf '%s\n' "$TEST_OUTPUT" >&2
        return 1
    fi
}

assert_contains() {
    local expected="$1"

    if [[ "$TEST_OUTPUT" != *"$expected"* ]]; then
        printf 'Expected output to contain: %s\n' "$expected" >&2
        printf '%s\n' "$TEST_OUTPUT" >&2
        return 1
    fi
}

assert_not_contains() {
    local unexpected="$1"

    if [[ "$TEST_OUTPUT" == *"$unexpected"* ]]; then
        printf 'Output unexpectedly contains: %s\n' "$unexpected" >&2
        printf '%s\n' "$TEST_OUTPUT" >&2
        return 1
    fi
}

assert_equals() {
    local expected="$1"
    local actual="$2"

    if [[ "$actual" != "$expected" ]]; then
        printf 'Expected: <%s>\nActual:   <%s>\n' \
            "$expected" "$actual" >&2
        return 1
    fi
}

assert_file_exists() {
    local path="$1"

    if [[ ! -f "$path" ]]; then
        printf 'Expected file to exist: %s\n' "$path" >&2
        return 1
    fi
}

assert_file_not_exists() {
    local path="$1"

    if [[ -e "$path" || -L "$path" ]]; then
        printf 'Expected file not to exist: %s\n' "$path" >&2
        return 1
    fi
}

assert_dir_exists() {
    local path="$1"

    if [[ ! -d "$path" ]]; then
        printf 'Expected directory to exist: %s\n' "$path" >&2
        return 1
    fi
}

assert_dir_not_exists() {
    local path="$1"

    if [[ -e "$path" || -L "$path" ]]; then
        printf 'Expected directory not to exist: %s\n' "$path" >&2
        return 1
    fi
}

run_test() {
    local name="$1"
    local test_function="$2"

    if "$test_function"; then
        printf '  PASS %s\n' "$name"
        TESTS_PASSED=$((TESTS_PASSED + 1))
    else
        printf '  FAIL %s\n' "$name"
        TESTS_FAILED=$((TESTS_FAILED + 1))
    fi
}

test_summary() {
    local total=$((TESTS_PASSED + TESTS_FAILED))

    printf '\n--------------------------------\n'
    printf 'Tests:  %d\n' "$total"
    printf 'Passed: %d\n' "$TESTS_PASSED"
    printf 'Failed: %d\n' "$TESTS_FAILED"
    printf '%s\n' '--------------------------------'

    ((TESTS_FAILED == 0))
}

run_project_integration() {
    local project_dir="$1"
    local preset="$2"

    local output=""

    if output="$(
        cd -- "$project_dir" &&
        cmake --preset "$preset" &&
        cmake --build --preset "$preset" &&
        ctest --preset "$preset" --no-tests=error
        2>&1
    )"; then
        TEST_STATUS=0
        TEST_OUTPUT="$output"
    else
        TEST_STATUS=$?
        TEST_OUTPUT="$output"

        printf 'Integration test failed: %s\n' "$preset" >&2
        printf '%s\n' "$TEST_OUTPUT" >&2
    fi
}

run_project_build() {
    local project_dir="$1"
    local preset="$2"

    local output=""

    if output="$(
        cd -- "$project_dir" &&
        cmake --preset "$preset" &&
        cmake --build --preset "$preset"
        2>&1
    )"; then
        TEST_STATUS=0
        TEST_OUTPUT="$output"
    else
        TEST_STATUS=$?
        TEST_OUTPUT="$output"

        printf 'Project build failed: %s\n' "$preset" >&2
        printf '%s\n' "$TEST_OUTPUT" >&2
    fi
}

run_project_verify() {
    local project_dir="$1"
    shift

    local output=""

    if output="$(
        cd -- "$project_dir" &&
        env "$@" bash scripts/verify.sh 2>&1
    )"; then
        TEST_STATUS=0
        TEST_OUTPUT="$output"
    else
        TEST_STATUS=$?
        TEST_OUTPUT="$output"

        printf 'Project verification failed.\n' >&2
        printf '%s\n' "$TEST_OUTPUT" >&2
    fi
}