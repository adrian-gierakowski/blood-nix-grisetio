{
  lib,
  b3sum,
  blood,
  bloodReleases,
  buildBloodPackage,
  fetchBloodDeps,
  callPackage,
  devShell,
  git,
  mkDevShell,
  mkShell,
  python3,
  runCommand,
  stdenv,
  testers,
  wasmtime,
  writeShellScriptBin,
  zlib,
}: let
  inherit (stdenv.hostPlatform) isLinux;
  sharedExtension = stdenv.hostPlatform.extensions.sharedLibrary;

  app = {
    pname = "app";
    version = "0.1.0";
    src = ../templates/app;
  };
  exports = {
    pname = "exports";
    version = "0.1.0";
    src = ./fixtures/exports;
    entry = "exports";
  };

  native = buildBloodPackage (app // {doLint = true;});
  withCustomPhases = (blood.buildBloodPackage (app
    // {
      configurePhase = ''
        test "$(blood --version | cut -d' ' -f2)" = ${blood.version}
        echo configure > phases
      '';
      buildPhase = "echo build >> phases";
      checkPhase = "echo check >> phases";
      installPhase = ''
        mkdir "$out"
        cp phases "$out/phases"
      '';
    })).overrideAttrs {
    postFixup = ''echo fixup >> "$out/phases"'';
  };
  withHooks = buildBloodPackage (app
    // {
      preConfigure = "echo preConfigure > phases";
      postConfigure = "echo postConfigure >> phases";
      preBuild = "echo preBuild >> phases";
      postBuild = "echo postBuild >> phases";
      preCheck = "echo preCheck >> phases";
      postCheck = "echo postCheck >> phases";
      preInstall = "echo preInstall >> phases";
      postInstall = ''
        echo postInstall >> phases
        cp phases "$out/phases"
      '';
    });
  development = buildBloodPackage (app
    // {
      binName = "app-dev";
      release = false;
      doCheck = false;
    });
  runtimeHost = buildBloodPackage (app
    // {
      binName = "app-host";
      doCheck = false;
      extraBuildFlags = ["--export-rt"];
    });
  libraryAsProgram = testers.testBuildFailure (buildBloodPackage (app
    // {
      pname = "library-as-program";
      extraBuildFlags = ["--cdylib"];
    }));
  wasm = buildBloodPackage (app // {target = "wasm32";});
  wasmRuntimeHost = testers.testBuildFailure (buildBloodPackage (app
    // {
      pname = "wasm-runtime-host";
      target = "wasm32";
      extraBuildFlags = ["--export-rt"];
    }));
  windows = buildBloodPackage (app // {target = "windows-x86_64";});
  cdylib = buildBloodPackage (exports // {emit = "cdylib";});
  staticlib = buildBloodPackage (exports // {emit = "staticlib";});
  wasmLibrary = buildBloodPackage (exports
    // {
      emit = "cdylib";
      target = "wasm32-unknown-unknown";
    });
  linked = buildBloodPackage {
    pname = "checksum";
    version = "0.1.0";
    src = ./fixtures/ffi;
    buildInputs = [zlib];
  };
  strictC = {
    pname = "strict-c";
    version = "0.1.0";
    src = ./fixtures/warnings-as-errors;
  };
  strict = buildBloodPackage strictC;
  strictDevelopment = buildBloodPackage (strictC // {release = false;});

  buildInShell = name: shell: src:
    shell.overrideAttrs {
      name = "blood-${name}";
      buildPhase = ''
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME" "$out/bin"
        cp -r --no-preserve=mode ${src} source
        cd source
        blood test
        blood build --dev -o "$out/bin/dev"
        blood build -o "$out/bin/release"
      '';
    };
  plainShell = mkShell {
    packages = [blood];
    buildInputs = [zlib];
  };
  linkedInDevShell = buildInShell "linked-in-dev-shell" (devShell.overrideAttrs {buildInputs = [zlib];}) ./fixtures/ffi;
  linkedInPlainShell = buildInShell "linked-in-plain-shell" plainShell ./fixtures/ffi;
  strictInDevShell = buildInShell "strict-in-dev-shell" devShell ./fixtures/warnings-as-errors;
  strictInPlainShell = buildInShell "strict-in-plain-shell" plainShell ./fixtures/warnings-as-errors;
  failingTest = testers.testBuildFailure (buildBloodPackage (app
    // {
      pname = "failing-test";
      postPatch = ''
        substituteInPlace main_tests.blood --replace-fail 'hello, blood' 'goodbye, blood'
      '';
    }));
  failingLint = testers.testBuildFailure (buildBloodPackage (app
    // {
      pname = "failing-lint";
      doCheck = false;
      doLint = true;
      postPatch = ''
        substituteInPlace main.blood --replace-fail '"hello, $name\n"' 'let unused = name.len()
            "hello, $name\n"'
      '';
    }));

  commitDates = {
    GIT_AUTHOR_DATE = "2000-01-01T00:00:00Z";
    GIT_COMMITTER_DATE = "2000-01-01T00:00:00Z";
  };
  normalizeBareRepository = ''
    rm -rf "$out/hooks" "$out/info" "$out/description" "$out/branches"
    printf '[core]\n\trepositoryformatversion = 0\n\tfilemode = true\n\tbare = true\n' >"$out/config"'';
  gitFixture =
    runCommand "blood-git-fixture" {
      nativeBuildInputs = [git];
      outputHashMode = "recursive";
      outputHash = "sha256-Zmgi8gvjkruS58MTrKtaAhRzZpqn1vt4cMXofyfdn74=";
      env = commitDates;
    } ''
      export HOME="$TMPDIR"
      mkdir -p "$TMPDIR/work"
      cp ${../templates/lib}/package.blood ${../templates/lib}/lib.blood "$TMPDIR/work/"
      cd "$TMPDIR/work"
      git init --quiet --initial-branch=main
      git add package.blood lib.blood
      git -c user.name=fixture -c user.email=fixture@invalid commit --quiet --message=fixture
      git tag v0.1.0
      git clone --quiet --bare "$TMPDIR/work" "$out"
      ${normalizeBareRepository}
    '';
  lockedGitApp = compiler:
    runCommand "blood-locked-git-app" {
      nativeBuildInputs = [compiler];
      env.BLOOD_PKG_ALLOW_LOCAL = "1";
    } ''
      export HOME="$TMPDIR"
      cp -r --no-preserve=mode ${../templates/workspace/app} "$out"
      cd "$out"
      substituteInPlace package.blood \
        --replace-fail 'name: "greeting"' 'name: "greeting", source: .Git { url: "file://${gitFixture}", tag: "v0.1.0" }'
      BLOOD_PKG_CACHE="$TMPDIR/cache" blood pkg lock
      rm -rf .blood
    '';
  buildLockedGitApp = {
    compiler,
    depsHash,
  }:
    buildBloodPackage {
      pname = "locked-git-app";
      version = "0.1.0";
      src = lockedGitApp compiler;
      blood = compiler;
      inherit depsHash;
      env.BLOOD_PKG_ALLOW_LOCAL = "1";
    };
  withAnyDepsHash = package:
    package.overrideAttrs (previous: {
      bloodDeps = previous.bloodDeps.overrideAttrs {
        fetchedDeps = unpinned previous.bloodDeps;
      };
    });
  dependent = withAnyDepsHash (buildLockedGitApp {
    compiler = blood;
    depsHash = lib.fakeHash;
  });
  hashedDependent = buildLockedGitApp {
    compiler = bloodReleases."0.0.22";
    depsHash = "sha256-cmkFpvwmBgY1kIAirbbEsKmzjbatauBAXOgThowIay0=";
  };
  historicalCache = {
    pname = "locked-git-app";
    version = "0.1.0";
    src = lockedGitApp bloodReleases."0.0.22";
    blood = bloodReleases."0.0.22";
    depsHash = "sha256-cmkFpvwmBgY1kIAirbbEsKmzjbatauBAXOgThowIay0=";
    env.BLOOD_PKG_ALLOW_LOCAL = "1";
  };
  directFixedDeps = fetchBloodDeps historicalCache;
  expectMissingLockWithCachedDeps = override: let
    withoutLock = fetchBloodDeps (historicalCache // override);
  in
    assert withoutLock.fixedOutput.outPath == directFixedDeps.fixedOutput.outPath;
      testers.testBuildFailure (withoutLock.overrideAttrs {
        fetchedDeps = directFixedDeps.fixedOutput;
      });
  missingCachedLock = expectMissingLockWithCachedDeps {src = app.src;};
  removedCachedLock = expectMissingLockWithCachedDeps {postPatch = "rm package.lock";};
  unpinned = cache:
    cache.fixedOutput.overrideAttrs {
      outputHash = null;
      outputHashAlgo = null;
      outputHashMode = null;
    };
  missingFetchLock = testers.testBuildFailure (unpinned (fetchBloodDeps (app // {depsHash = lib.fakeHash;})));
  rewritingCompiler =
    (writeShellScriptBin "blood" ''
      ${lib.getExe blood} "$@"
      status=$?
      if [ "$status" != 0 ]; then exit "$status"; fi
      printf '\n' >> package.lock
      exit 73
    '')
    // {inherit (blood) version;};
  rewrittenFetchLock = testers.testBuildFailure (unpinned (fetchBloodDeps {
    pname = "rewritten-fetch-lock";
    version = "0.1.0";
    src = lockedGitApp blood;
    blood = rewritingCompiler;
    depsHash = lib.fakeHash;
    env.BLOOD_PKG_ALLOW_LOCAL = "1";
  }));

  officialRepository =
    runCommand "blood-official-repository" {
      nativeBuildInputs = [git];
      env = commitDates;
    } ''
      export HOME="$TMPDIR"
      mkdir -p "$TMPDIR/work/pkg/greeting"
      cp -r --no-preserve=mode ${./fixtures/host-info/lib} "$TMPDIR/work/pkg/host_info"
      cp ${../templates/lib}/package.blood ${../templates/lib}/lib.blood "$TMPDIR/work/pkg/greeting/"
      echo 'Workspace { members: ["pkg/*"] }' >"$TMPDIR/work/workspace.blood"
      cd "$TMPDIR/work"
      git init --quiet --initial-branch=main
      git add .
      git -c user.name=fixture -c user.email=fixture@invalid commit --quiet --message=fixture
      git tag v${blood.version}
      git clone --quiet --bare "$TMPDIR/work" "$out"
      ${normalizeBareRepository}
    '';
  officialRepositoryUrl = "file://${officialRepository}";
  lockAgainstOfficial = pname: src:
    runCommand "blood-${pname}-source" {
      nativeBuildInputs = [blood];
      BLOOD_PKG_OFFICIAL_REPO = officialRepositoryUrl;
    } ''
      export HOME="$TMPDIR"
      cp -r --no-preserve=mode ${src} "$out"
      cd "$out"
      substituteInPlace package.blood --replace-fail 'Dep {' 'Dep { source: .Blood,'
      BLOOD_PKG_CACHE="$TMPDIR/cache" blood pkg lock
      rm -rf .blood
    '';
  buildAgainstOfficial = {
    pname,
    src,
    buildInputs ? [],
  }:
    withAnyDepsHash (buildBloodPackage {
      inherit pname buildInputs;
      version = "0.1.0";
      src = lockAgainstOfficial pname src;
      depsHash = lib.fakeHash;
      env.BLOOD_PKG_OFFICIAL_REPO = officialRepositoryUrl;
    });
  officialDependent = buildAgainstOfficial {
    pname = "locked-official-app";
    src = ../templates/workspace/app;
  };
  externalCSource = buildAgainstOfficial {
    pname = "host-info-app";
    src = ./fixtures/host-info/app;
    buildInputs = [zlib];
  };
  unreadableLock = testers.testBuildFailure (buildBloodPackage {
    pname = "unreadable-lock";
    version = "0.1.0";
    src = lockedGitApp blood;
  });

  officialProject = ./fixtures/projects/lock-pin;
  buildLocked = release: args:
    buildBloodPackage ({
        version = "0.1.0";
        src = officialProject;
        allowOldToolchain = lib.versionOlder release blood.oldestPin;
      }
      // args);
  lockedOfficial = buildLocked "0.0.21" {pname = "locked-official";};
  directOfflineDeps = fetchBloodDeps {
    pname = "locked-official";
    version = "0.1.0";
    src = officialProject;
    allowOldToolchain = true;
  };
  redirectedOfficial = buildLocked "0.0.21" {
    pname = "redirected-official";
    env.BLOOD_PKG_OFFICIAL_REPO = "https://example.com/blood.git";
  };
  redirectedToolchain = buildLocked "0.0.21" {
    pname = "redirected-toolchain";
    env = {
      BLOOD_PKG_OFFICIAL_REPO = "";
      BLOOD_TOOLCHAIN_REPO = "example/blood";
    };
  };
  generatedSource = buildLocked "0.0.22" {
    pname = "generated-source";
    src = runCommand "blood-generated-source" {} ''cp -r ${officialProject} "$out"'';
    lockFile = ./fixtures/projects/package-and-lock-pins/package.lock;
  };
  tamperedHash =
    testers.testBuildFailure
    (buildLocked "0.0.21" {
      pname = "tampered-hash";
      lockFile = ./fixtures/locks/tampered-hash.lock;
    }).bloodDeps;

  makeOfflineDeps = callPackage ../pkgs/build-blood-package/offline-deps.nix;
  defaultReleaseProject = callPackage ./default-release.nix {inherit blood;};
  defaultRelease =
    (buildBloodPackage {
      pname = "default-release";
      version = "0.1.0";
      src = defaultReleaseProject.source;
    })
    .overrideAttrs {bloodDeps = defaultReleaseProject.deps {};};

  gitPackages =
    runCommand "blood-git-packages" {
      nativeBuildInputs = [git];
      env = commitDates;
    } ''
      export HOME="$TMPDIR" GIT_DIR="$out"
      git config --global user.name fixture
      git config --global user.email fixture@invalid
      git init --quiet --bare --template= --initial-branch=main
      cp -r --no-preserve=mode ${./fixtures/git-deps/repository} work
      cd work
      export GIT_WORK_TREE="$PWD"
      printf 'one\r\ntwo\n' >mixed-line-endings.txt
      printf '$Id: expanded$\n' >keyword.txt
      echo ignored >ignored.log
      ln -s keyword.txt link
      install -m755 /dev/null script
      git add mixed-line-endings.txt keyword.txt ignored.log link script packages/greeting
      printf '* text=auto\nkeyword.txt ident\n' >.gitattributes
      echo '*.log' >.gitignore
      git add .gitattributes .gitignore
      git commit --quiet --message=greeting
      git tag --annotate --message=greeting v0.1.0
      git add packages/farewell
      git commit --quiet --message=farewell
    '';
  fetchGitSource = callPackage ../pkgs/build-blood-package/fetch-git-source.nix {};
  gitPackagesAt = revision:
    runCommand "blood-git-packages-tree" {nativeBuildInputs = [git];} ''
      cp -r --no-preserve=mode ${gitPackages} repository
      cd repository
      mkdir info "$out"
      echo '* -text -ident' >info/attributes
      git archive ${revision} | tar -x -C "$out"
    '';
  fetchFromFixture = {
    commit,
    tags,
    ...
  }: {
    tree = gitPackagesAt commit;
    inherit (fetchGitSource {
      inherit commit tags;
      url = "file://${gitPackages}";
    }) commitObject;
  };
  buildGitDependent = pname: fetchGitSource:
    buildBloodPackage.override {offlineDeps = makeOfflineDeps {inherit fetchGitSource;};} {
      inherit pname;
      version = "0.1.0";
      src = ./fixtures/git-deps/project;
      entry = "app.main";
    };
  gitDependent = buildGitDependent "git-dependent" fetchFromFixture;
  gitLock = (import ../pkgs/lock.nix {inherit lib;}).readLock {src = ./fixtures/git-deps/project;};
  localFixtureUrl = "file://${gitPackages}";
  fixtureMirrorCommands =
    lib.concatMapStringsSep "\n" (dep: let
      tags = lib.optional (lib.hasPrefix "refs/tags/" dep.ref) dep.ref;
      source = fetchFromFixture {
        inherit (dep) commit;
        inherit tags;
      };
    in "bash ${../pkgs/build-blood-package/git-mirror.sh} ${lib.escapeShellArgs ([localFixtureUrl dep.commit source.tree source.commitObject] ++ tags)}")
    gitLock.deps;
  fixtureCache = name: offline:
    runCommand name {
      nativeBuildInputs = [blood git b3sum];
      env.BLOOD_PKG_ALLOW_LOCAL = "1";
    } ''
      export HOME="$TMPDIR/home" BLOOD_PKG_CACHE="$out"
      mkdir -p "$HOME"
      cp -r --no-preserve=mode ${./fixtures/git-deps/project} project
      cd project
      substituteInPlace package.lock app/package.blood \
        --replace-fail https://example.com/packages.git ${localFixtureUrl}
      ${lib.optionalString offline fixtureMirrorCommands}
      blood pkg fetch ${lib.optionalString offline "--offline"}
      rm -rf "$out/git"
    '';
  gitReferenceCache = fixtureCache "blood-git-reference-cache" false;
  gitMirrorCache = fixtureCache "blood-git-mirror-cache" true;
  workspaceCacheShell = (mkDevShell {pkgCache = gitMirrorCache;}).overrideAttrs {
    name = "blood-workspace-cache-shell";
    buildPhase = ''
      export HOME="$TMPDIR/home" BLOOD_OFFLINE=1 BLOOD_PKG_ALLOW_LOCAL=1
      mkdir -p "$HOME" workspace/app workspace/sandbox
      cp -r --no-preserve=mode ${./fixtures/git-deps/project}/. workspace/
      cd workspace
      substituteInPlace package.lock app/package.blood \
        --replace-fail https://example.com/packages.git ${localFixtureUrl}
      cp -r --no-preserve=mode app/. sandbox/
      cp package.lock sandbox/
      git init --quiet app
      git init --quiet sandbox
      workspace="$PWD"
      enter() {
        eval "$shellHook"
      }
      (
        cd app
        export BLOOD_PKG_CACHE="$workspace/member-cache"
        enter 2>diagnostic
        grep -F 'BLOOD_PKG_CACHE is not a usable absolute cache path' diagnostic
        test ! -e "$BLOOD_PKG_CACHE"
        unset BLOOD_PKG_CACHE
        export XDG_CACHE_HOME="$TMPDIR/member-xdg"
        enter
        diff -r ${gitMirrorCache} "$XDG_CACHE_HOME/blood/v1/pkgs"
        blood pkg fetch --offline
      )
      seed_standalone() (
        cd sandbox
        export XDG_CACHE_HOME="$workspace/$1-xdg"
        enter
        diff -r ${gitMirrorCache} "$XDG_CACHE_HOME/blood/v1/pkgs"
        blood pkg fetch --offline
        for variable in BLOOD_PKG_CACHE BLOOD_CACHE_DIR; do
          (
            destination="$workspace/$1-$variable"
            export "$variable=$destination"
            if [ "$variable" = BLOOD_CACHE_DIR ]; then destination="$destination/v1/pkgs"; fi
            enter
            diff -r ${gitMirrorCache} "$destination"
            blood pkg fetch --offline
          )
        done
      )
      seed_standalone literal
      printf '%s\n' 'Workspace { members: (["app"]) }' >workspace.blood
      seed_standalone grouped-list
      printf '%s\n' 'Workspace { members: [("app")] }' >workspace.blood
      seed_standalone grouped-string
      for manifest in 'Workspace { members: (["app"],) }' 'Workspace { members: [("app",)] }'; do
        printf '%s\n' "$manifest" >workspace.blood
        (
          cd sandbox
          export BLOOD_PKG_CACHE="$workspace/tuple-cache"
          enter 2>diagnostic
          grep -F 'BLOOD_PKG_CACHE is not a usable absolute cache path' diagnostic
          test ! -e "$BLOOD_PKG_CACHE"
        )
      done
      touch "$out"
    '';
  };
  incompleteTree =
    testers.testBuildFailure
    (buildGitDependent "incomplete-tree" (source: fetchFromFixture source // {tree = gitPackagesAt "v0.1.0";})).bloodDeps;
  movedTag =
    testers.testBuildFailure
    ((fetchGitSource {
        url = "file://${gitPackages}";
        commit = "0123456789abcdef0123456789abcdef01234567";
        tags = ["refs/tags/v0.1.0"];
      }).commitObject.overrideAttrs {
        outputHash = null;
        outputHashAlgo = null;
        outputHashMode = null;
      });
in
  assert lib.assertMsg (lib.hasSuffix "/bin/app.exe" (lib.getExe windows)) "lib.getExe of a Windows build differs from the program that it installs";
  assert directOfflineDeps.drvPath == lockedOfficial.bloodDeps.drvPath;
  assert directFixedDeps.drvPath == hashedDependent.bloodDeps.drvPath;
  assert fetchBloodDeps app == null && native.bloodDeps == null;
    runCommand "build-blood-package-check" {
      nativeBuildInputs = [python3 wasmtime];
      inherit workspaceCacheShell;
    } ''
      export HOME="$TMPDIR"
      printf '%s\n' configure build check fixup | cmp - ${withCustomPhases}/phases
      printf '%s\n' preConfigure postConfigure preBuild postBuild preCheck postCheck preInstall postInstall | cmp - ${withHooks}/phases
      test "$(${lib.getExe native})" = "hello, app"
      test "$(${development}/bin/app-dev)" = "hello, app"
      test "$(${lib.getExe runtimeHost})" = "hello, app"
      test "$(${lib.getExe dependent})" = "hello, workspace"
      test "$(${lib.getExe hashedDependent})" = "hello, workspace"
      test "$(${lib.getExe officialDependent})" = "hello, workspace"
      test "$(${lib.getExe externalCSource})" = "$(python3 -I -c 'import resource; print(resource.getpagesize())')"
      test "$(${lib.getExe linked})" = "$((0xcbf43926))"
      ${lib.optionalString isLinux ''
        grep -Fq __blood_rt_tls ${lib.getExe runtimeHost}
        for program in ${linkedInDevShell}/bin/dev ${linkedInDevShell}/bin/release ${linkedInPlainShell}/bin/dev ${linkedInPlainShell}/bin/release; do
          test "$("$program")" = "$((0xcbf43926))"
        done
        for program in ${lib.getExe strict} ${lib.getExe strictDevelopment} ${strictInDevShell}/bin/dev ${strictInDevShell}/bin/release ${strictInPlainShell}/bin/dev ${strictInPlainShell}/bin/release; do
          test "$("$program")" = 42
        done
      ''}

      test "$(head -c 4 ${wasm}/lib/app.wasm | od -An -tx1 | tr -d ' ')" = 0061736d
      wasmtime compile ${wasm}/lib/app.wasm -o app.cwasm

      test "$(wasmtime run --invoke exports_add ${wasmLibrary}/lib/exports.wasm 2 40 2>/dev/null)" = 42
      python3 -I -c 'import ctypes, sys; sys.exit(ctypes.CDLL(sys.argv[1]).exports_add(2, 40) != 42)' \
        ${cdylib}/lib/libexports${sharedExtension}
      grep -Fq 'cannot combine with --cdylib' ${libraryAsProgram}/testBuildFailure.log
      grep -Fq 'cannot combine with --export-rt' ${wasmRuntimeHost}/testBuildFailure.log
      grep -Fq 'passed=0 failed=1' ${failingTest}/testBuildFailure.log
      grep -Fq 'lint[unused_local]' ${failingLint}/testBuildFailure.log
      grep -Fq 'Set lockFile = ./package.lock' ${unreadableLock}/testBuildFailure.log
      grep -Fq 'package.lock is missing' ${missingFetchLock}/testBuildFailure.log
      grep -Fq 'package.lock is missing' ${missingCachedLock}/testBuildFailure.log
      grep -Fq 'package.lock is missing' ${removedCachedLock}/testBuildFailure.log
      grep -Fq 'blood pkg fetch changed package.lock' ${rewrittenFetchLock}/testBuildFailure.log
      test ${lockedOfficial.blood.version} = 0.0.21
      test ${generatedSource.blood.version} = 0.0.22
      for app in ${lib.concatMapStringsSep " " lib.getExe [lockedOfficial redirectedOfficial redirectedToolchain generatedSource defaultRelease]}; do
        test "$("$app")" = '<h1 id="locked">Locked</h1>'
      done
      test "$(${lib.getExe gitDependent})" = "hello and goodbye 33"
      compare_caches() {
        python3 ${./compare-package-caches.py} ${gitReferenceCache} "$1"
      }
      compare_caches ${gitMirrorCache}
      cp -r --no-preserve=mode ${gitMirrorCache} tampered-cache
      tree_file=$(find tampered-cache -name lib.blood -print -quit)
      cp "$tree_file" original
      printf '\n' >> "$tree_file"
      if compare_caches tampered-cache; then exit 1; fi
      cp original "$tree_file"
      chmod +x "$tree_file"
      if compare_caches tampered-cache; then exit 1; fi
      chmod -x "$tree_file"
      receipt=$(find tampered-cache -name '.git-*' -print -quit)
      test -n "$receipt"
      rm "$receipt"
      if compare_caches tampered-cache; then exit 1; fi
      grep -Fq 'package hash mismatch before parse: md' ${tamperedHash}/testBuildFailure.log
      grep -Fq "the fetched files differ from the commit's tree" ${incompleteTree}/testBuildFailure.log
      grep -Fq 'package.lock says refs/tags/v0.1.0' ${movedTag}/testBuildFailure.log
      test "$(head -c 7 ${staticlib}/lib/libexports.a)" = '!<arch>'
      touch "$out"
    ''
