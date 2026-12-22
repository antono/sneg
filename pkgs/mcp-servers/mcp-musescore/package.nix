{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  python3,
  makeWrapper,
}:

let
  # nixpkgs moved `mcp` to 2.x and marked fastmcp 3.x broken against it; until
  # fastmcp 4 lands there, keep this server's closure on the 1.x SDK. Older
  # nixpkgs without `mcp_1` still has 1.x as plain `mcp`.
  python = python3.override {
    self = python;
    packageOverrides = final: prev: lib.optionalAttrs (prev ? mcp_1) { mcp = final.mcp_1; };
  };

  # Upstream asks for fastmcp>=4,<5; nixpkgs has 3.4.7. Everything the server
  # imports from it — FastMCP, fastmcp.apps, ToolResult, ToolError — is already
  # in 3.x, and the check below runs upstream's suite against this env.
  pythonDeps = ps: [
    ps.fastmcp
    ps.pillow
    ps.pydantic
    ps.pypdfium2
    ps.websockets
  ];
  pythonEnv = python.withPackages pythonDeps;
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "mcp-musescore";
  version = "0.4.0";

  src = fetchFromGitHub {
    owner = "ghchen99";
    repo = "mcp-musescore";
    tag = "v${finalAttrs.version}";
    hash = "sha256-zh8MNB/UZqNCDAQhpYz3Eik5ELdJoCnSNJaWiBSS8YE=";
  };

  nativeBuildInputs = [ makeWrapper ];

  # Upstream's Makefile installs through `uv sync`; this derivation installs
  # the sources itself in installPhase.
  dontBuild = true;

  # tests/ drives the server against a mock of the QML plugin's websocket, so
  # it needs no MuseScore.
  #
  # Assertions read fields of fastmcp 4's models, which renamed them to
  # snake_case; on 3.x they still carry the protocol's own camelCase names.
  # The server never touches them, so the tests are pointed at the 3.x spelling
  # rather than dropped — they still check what they were written to.
  doCheck = true;
  preCheck = ''
    substituteInPlace tests/test_server.py \
      --replace-fail 'tool.input_schema' 'tool.inputSchema'
    substituteInPlace tests/test_voice_tools.py \
      --replace-fail 'tool.input_schema' 'tool.inputSchema' \
      --replace-fail '.read_only_hint' '.readOnlyHint' \
      --replace-fail '.destructive_hint' '.destructiveHint'
  '';
  nativeCheckInputs = [ (python.withPackages (ps: pythonDeps ps ++ [ ps.pytest ])) ];
  checkPhase = ''
    runHook preCheck
    pytest -p no:cacheprovider
    runHook postCheck
  '';

  # Upstream's pyproject.toml builds through `uv sync` (see dontBuild), and the
  # server is a top-level server.py importing from ./src rather than an
  # installed module. Install the sources verbatim and wrap the interpreter;
  # Python puts the script's own directory on sys.path, so the `src` package
  # resolves at runtime.
  installPhase = ''
    runHook preInstall

    mkdir -p $out/share/mcp-musescore
    cp -r server.py src $out/share/mcp-musescore/

    # The other half is a QML plugin the user must copy into MuseScore's own
    # plugins directory; ship it here so there is something to point at.
    install -Dm644 musescore-mcp-websocket.qml \
      $out/share/mcp-musescore/musescore-mcp-websocket.qml

    makeWrapper ${lib.getExe pythonEnv} $out/bin/mcp-musescore \
      --add-flags "$out/share/mcp-musescore/server.py"

    runHook postInstall
  '';

  meta = {
    description = "MCP server that drives MuseScore: compose, add lyrics, navigate scores";
    homepage = "https://github.com/ghchen99/mcp-musescore";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ antono ];
    mainProgram = "mcp-musescore";
    platforms = lib.platforms.all;
  };
})
