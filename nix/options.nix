# Reads the tracked defaults and layers an optional local override on top.
#   defaults: path to defaults/options.toml
#   local:    attrset parsed from the machine's local file ({} if none)
{ lib }:
{ defaults, local ? { } }:
lib.recursiveUpdate (builtins.fromTOML (builtins.readFile defaults)) local
