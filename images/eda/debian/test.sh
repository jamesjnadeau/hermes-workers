#!/usr/bin/env bash
# Smoke test for eda:debian — everything dev:debian has, plus KiCad 10, Konnect and tscircuit.
. /tests/lib.sh
. /images/dev/debian/test.sh --no-finish
# Before anything runs konnect, which writes ~/.konnect itself.
run "no konnect licence baked in" sh -c 'test ! -e /var/lib/pn/.konnect && test ! -e "$HOME/.konnect"'

run "kicad-cli is KiCad 10"   sh -c 'kicad-cli --version | grep -q "^10\."'
run "kicad GUI binary"        sh -c 'command -v kicad pcbnew eeschema >/dev/null'
run "kicad symbols+footprints" sh -c 'ls /usr/share/kicad/symbols/Device.kicad_sym /usr/share/kicad/footprints/Resistor_SMD.pretty >/dev/null'
run "apt back on trixie only" sh -c '! grep -rqs forky /etc/apt/sources.list.d /etc/apt/preferences.d'
run "python3 still works"     sh -c 'python3 -c "import yaml, ssl, sqlite3"'
run "konnect is pinned"       sh -c 'konnect --version | grep -q "0.25.0"'
run "konnect speaks MCP"      sh -c 'printf "%s\n%s\n%s\n" "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{},\"clientInfo\":{\"name\":\"t\",\"version\":\"0\"}}}" "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}" "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}" | timeout 20 konnect 2>/dev/null | grep -q list_toolboxes'
run "kicad-cli exports a schematic" sh -c 'd=$(mktemp -d) && cd "$d" && printf "(kicad_sch (version 20250114) (generator test) (uuid 00000000-0000-0000-0000-000000000001) (paper \"A4\") (lib_symbols))\n" > t.kicad_sch && kicad-cli sch export pdf t.kicad_sch -o t.pdf >/dev/null && test -s t.pdf'
run "tsci is pinned, bun on PATH" sh -c 'tsci --version | grep -q 0.0.2397 && bun --version | grep -q "^1\.4\."'
run "tsci builds a circuit"   sh -c 'd=$(mktemp -d) && cd "$d" && mkdir -p x && printf "export default () => (<board width=\"10mm\" height=\"10mm\"><resistor name=\"R1\" resistance=\"1k\" footprint=\"0402\" pcbX={0} pcbY={0} /></board>)\n" > x/a.circuit.tsx && printf "{\"name\":\"t\",\"private\":true}\n" > package.json && tsci build x/a.circuit.tsx >/dev/null 2>&1; find . -name circuit.json | grep -q .'
# Project dir under /var/lib/pn, not /tmp: Hermes mounts /tmp noexec, where bun postinstall cannot run its binary.
run "npm project install keeps bun working" sh -c 'd=$(mktemp -d -p /var/lib/pn) && cd "$d" && echo "{\"name\":\"t\",\"private\":true}" > package.json && npm i bun@1.4.0 >/dev/null 2>&1 && ./node_modules/.bin/bun --version | grep -q "^1\.4\."; rc=$?; cd /; rm -rf "$d"; exit $rc'

_maybe_finish "$@"
