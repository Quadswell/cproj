# cproj

A lightweight Bash-based C project generator using CMake, Ninja, and LLVM tooling.

`cproj` creates ready-to-develop C17 or C23 project scaffolds with a consistent build environment, compiler configuration, testing infrastructure, formatting rules, and static analysis support.

It is designed to eliminate repetitive project setup and provide a maintainable starting point for C development.

## Features

- **C17 and C23** — Choose the C language standard when generating a project.
- **Clang and GCC** — Select the compiler, with its absolute path explicitly recorded in CMake presets.
- **CMake and Ninja** — Modern CMake-based build configuration.
- **CMake Presets** — Ready-to-use Debug, Release, RelWithDebInfo, and AddressSanitizer configurations.
- **CTest integration** — Optional smoke tests with a dedicated testing configuration.
- **Sanitizer support** — Reusable sanitizer configuration through a dedicated CMake interface target.
- **clang-format** — LLVM-based formatting configuration.
- **clang-tidy** — Static analysis configuration with project source and header filtering.
- **VS Code integration** — Preconfigured CMake Tools, clangd, and LLDB development settings.
- **Verification script** — A single script to configure, build, test, check formatting, and run static analysis when available.
- **Atomic project generation** — Generates the project in a temporary directory and publishes it only after generation completes successfully.

## Requirements

- Bash
- CMake 3.25 or later
- Ninja
- Clang or GCC

Developer tools used by the generated project:

- clang-format-23 (required by the verification script)
- clang-tidy-23 (optional; static analysis is skipped when unavailable)

The generated project records the selected compiler's absolute path in `CMakePresets.json`.

## Quick Start

Make the script executable:

```sh
chmod +x cproj.sh
```

Generate a C23 project using the default compiler:

```sh
./cproj.sh
```

Generate a project with a specified name:

```sh
./cproj.sh --name my_app
```

Specify an output directory:

```sh
./cproj.sh --dir ./my_app
```

Select C17 and GCC:

```sh
./cproj.sh --name my_app --standard 17 --compiler gcc
```

Generate a project without tests:

```sh
./cproj.sh --name my_app --no-tests
```

The generator automatically selects an available project directory when neither a name nor an output directory is specified.

## Command-Line Options

| Option | Description |
|---|---|
| `-n, --name NAME` | Set the project name |
| `-d, --dir DIR` | Set the output directory |
| `-s, --standard VERSION` | Select C standard: `17` or `23` |
| `-c, --compiler COMPILER` | Select compiler: `clang` or `gcc` |
| `--no-tests` | Generate the project without CTest smoke tests |
| `-v, --version` | Display version information |
| `-h, --help` | Display help information |

When `--dir` is specified without `--name`, the project name is derived from the output directory's basename.

## Generated Project

A generated project has the following structure:

```text
your_project/
├── .clangd
├── .clang-format
├── .clang-tidy
├── .editorconfig
├── .gitattributes
├── .gitignore
├── CMakeLists.txt
├── CMakePresets.json
├── README.md
├── cmake/
│   └── CompilerWarnings.cmake
├── include/
│   └── your_project/
│       ├── app.h
│       └── version.h
├── scripts/
│   └── verify.sh
├── src/
│   ├── app.c
│   └── main.c
├── tests/
│   └── CMakeLists.txt
└── .vscode/
    ├── extensions.json
    ├── launch.json
    └── settings.json
```

The project structure is generated according to the selected options. Test-related configuration is disabled when `--no-tests` is specified.

## Build Configurations

The generated project provides the following CMake configure and build presets:

| Preset | Purpose |
|---|---|
| `debug` | Development and debugging |
| `release` | Optimized release builds |
| `relwithdebinfo` | Optimized builds with debug information |
| `asan` | AddressSanitizer-enabled builds |

For example, configure and build the Debug preset:

```sh
cmake --preset debug
cmake --build --preset debug
```

Run the tests when enabled:

```sh
ctest --preset debug
```

Build the Release preset:

```sh
cmake --preset release
cmake --build --preset release
```

Run the generated application:

```sh
./build/debug/my_app --help
./build/debug/my_app --version
```

## Compiler Configuration

The selected compiler is explicitly configured in `CMakePresets.json`.

CMake caches the compiler selection in each build directory. If you change the compiler, update `CMAKE_C_COMPILER` in all configure presets and remove the corresponding build directories before reconfiguring.

For example:

```sh
rm -rf build/debug build/asan
```

## Verification

Each generated project includes a verification script:

```sh
./scripts/verify.sh
```

The script configures and builds the Debug preset, runs tests when enabled, checks compiler information and code formatting, and performs static analysis when `clang-tidy` is available.

## Installation

The generated project supports standard CMake installation:

```sh
cmake --install build/release --prefix "$HOME/.local"
```

## Version

Current release: **v2.3.0**

See [Releases](https://github.com/Quadswell/cproj/releases) for version history and release notes.

## Author

Created by [Wen Mai](https://blog.quadswell.com/), author of [Structural Echoes](https://blog.quadswell.com/).

## License

This project is licensed under the
[PolyForm Noncommercial License 1.0.0](LICENSE).

Commercial use requires a separate license from the copyright holder.