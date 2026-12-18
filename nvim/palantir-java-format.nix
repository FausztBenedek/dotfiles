# Palantir publishes no distribution package, but its Maven Central artifacts include
# self-contained native-image CLIs. There is no build for x86_64-darwin; `null` is returned there.
{ lib, stdenv, fetchurl, autoPatchelfHook, zlib }:
let
  version = "2.103.0";
  sources = {
    aarch64-darwin = {
      platform = "macos_aarch64";
      hash = "sha256-Wl1wkmE1FFNI7vE1gX5RhdTo09GSuVGN4k4zz90MguY=";
    };
    aarch64-linux = {
      platform = "linux-glibc_aarch64";
      hash = "sha256-KxAi0+WgYsVldV5paAB+Nz1rh9rkraIGi4jNiuQ68RY=";
    };
    x86_64-linux = {
      platform = "linux-glibc_x86-64";
      hash = "sha256-oSHBp8DhYItdbtPX9KP7sB650vP1jy1JfxKE+AGuGJY=";
    };
  };
  source = sources.${stdenv.hostPlatform.system} or null;
in
if source == null then null else
stdenv.mkDerivation {
  pname = "palantir-java-format";
  inherit version;

  src = fetchurl {
    url = "https://repo1.maven.org/maven2/com/palantir/javaformat/palantir-java-format-native/${version}/palantir-java-format-native-${version}-nativeImage-${source.platform}.bin";
    inherit (source) hash;
  };

  dontUnpack = true;
  # Stripping would invalidate the code signature of the macOS binary.
  dontStrip = true;

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib zlib ];

  installPhase = ''
    install -Dm755 $src $out/bin/palantir-java-format
  '';

  meta = {
    description = "Lambda-friendly, 120 character Java formatter";
    homepage = "https://github.com/palantir/palantir-java-format";
    license = lib.licenses.asl20;
    mainProgram = "palantir-java-format";
  };
}
