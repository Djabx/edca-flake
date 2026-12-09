{
  lib,
  rustPlatform,
  pkg-config,
  makeWrapper,
  writeText,
  openssl,
  speechd,
  libxkbcommon,
  libglvnd,
  wayland,
  libx11,
  libxcursor,
  libxrandr,
  libxi,
  # File name 3DMigoto is installed under in the game folder. Set it to something
  # else (e.g. "d3d11_3dmigoto.dll") to let another mod, such as ED-UP, own d3d11.dll
  # and chain to this one.
  dllName ? "d3d11.dll",
}:

let
  src = lib.cleanSource ./. ;
  src3dmigoto = ./3dmigoto/edcas-client-3dmigoto-x64.zip;
  edcasZipHook = writeText "edcas-3dmigoto-zip-hook.rs" ''
    if let Ok(path) = std::env::var("EDCAS_3DMIGOTO_ZIP") {
        if !path.is_empty() {
            let zip = fs::read(&path).map_err(|e| format!("cannot read 3DMigoto bundle from {path}: {e}"))?;
            return Ok(Bundle { zip });
        }
    }
  '';
  cargoToml = builtins.fromTOML (builtins.readFile "${src}/crates/client/Cargo.toml");
in
rustPlatform.buildRustPackage {
  pname = "edcas-client";
  version = cargoToml.package.version;

  inherit src;

  cargoLock = {
    lockFile = "${src}/Cargo.lock";
  };

  nativeBuildInputs = [
    pkg-config
    makeWrapper
    rustPlatform.bindgenHook
  ];

  buildInputs = [
    openssl
    speechd
    libxkbcommon
    libglvnd
    wayland
    libx11
    libxcursor
    libxrandr
    libxi
  ];

  # Make the shader mods installer take the 3DMigoto zip from EDCAS_3DMIGOTO_ZIP (the
  # nix store copy) instead of downloading it. The hook goes right after the opening
  # line of `download`, so it does not depend on the function's parameter list, which
  # upstream changes now and then (it gained a `progress` callback in 0.43.3xx).
  postPatch = lib.optionalString (src3dmigoto != null) ''
    sed -i '/^pub fn download(base_url: &str.*{$/r ${edcasZipHook}' crates/client/src/shader_mods.rs
    grep -q EDCAS_3DMIGOTO_ZIP crates/client/src/shader_mods.rs \
      || { echo "postPatch: could not find shader_mods::download to hook, upstream changed it" >&2; exit 1; }
  ''
  # Only the game-folder paths change; the zip entry stays d3d11.dll. The tests
  # hard-code the default name, so they only run with it.
  + lib.optionalString (dllName != "d3d11.dll") ''
    sed -i '1,1855{
      s|dir\.join("d3d11\.dll")|dir.join("${dllName}")|g
      s|"d3d11\.dll\.off"|"${dllName}.off"|g
      s|"d3d11\.dll\.official"|"${dllName}.official"|g
      s|"d3d11\.dll\.edcas"|"${dllName}.edcas"|g
    }' crates/client/src/shader_mods.rs
  '';
  doCheck = dllName == "d3d11.dll";

  postInstall = ''
    wrapProgram $out/bin/edcas-client \
      ${lib.optionalString (src3dmigoto != null) "--set EDCAS_3DMIGOTO_ZIP \"${src3dmigoto}\""} \
      --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          libglvnd
          libxkbcommon
          wayland
          libx11
          libxcursor
          libxrandr
          libxi
          speechd
        ]
      }

    install -Dm644 crates/client/packaging/edcas.desktop $out/share/applications/edcas-client.desktop
    substituteInPlace $out/share/applications/edcas-client.desktop \
      --replace-fail "Exec=/usr/bin/edcas-client" "Exec=edcas-client" \
      --replace-fail "Icon=/usr/share/edcas-client/edcas_128.png" "Icon=edcas"
    install -Dm644 assets/graphics/logo/edcas_128.png $out/share/icons/hicolor/128x128/apps/edcas.png
  '';

  meta = {
    description = "Elite Dangerous Commander Assistant System — desktop client";
    homepage = "https://edcas.de";
    license = lib.licenses.asl20;
    platforms = lib.platforms.linux;
    mainProgram = "edcas-client";
  };
}
