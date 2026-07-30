# Exp Share Mod

Exp Share is a gameplay mod for the Pokemon Red LOVE2D engine (Mod API v2).

It distributes experience points to party members that did not directly fight, with configurable rules so you can tune progression to your preferred pace.

## Features

- Share EXP with non-active party members.
- Choose who receives shared EXP:
  - Full team
  - Participants only
  - Non-fainted team
- Set a global EXP multiplier.
- Optional leader bonus for the first party slot.
- Optional split penalty to divide EXP among recipients.
- Optional debug logging in the console.

## Configuration

In-game mod options:

- `mode` (choice)
  - `full_team` (default): all valid party members can receive EXP.
  - `participants`: only participating Pokemon are considered.
  - `alive_team`: only non-fainted Pokemon are considered.
- `multiplier` (number, default `1.0`, range `0.1` to `10.0`).
- `leader_bonus` (toggle, default `false`).
- `split_penalty` (toggle, default `true`).
- `debug_logs` (toggle, default `true`).

## Requirements

- Pokemon Red LOVE2D engine with Mod API `2`.
- Compatible with game versions in the range:
  - `>=0.0.0-dev <1.0.0`

## Installation

1. Place this folder inside your mods directory.
2. Ensure the folder contains `manifest.json` and `main.lua` at the root.
3. Enable the mod from your mod manager or game launcher.

## Project Structure

- `manifest.json`: mod metadata and compatibility.
- `main.lua`: mod entry point and gameplay logic.

## License

This project is licensed under the MIT License. See the `LICENSE` file for details.
