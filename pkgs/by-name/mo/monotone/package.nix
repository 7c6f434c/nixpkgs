{
  lib,
  stdenv,
  fetchurl,
  fetchFromForgejo,
  fetchFromGitHub,
  botan3,
  boost,
  zlib,
  libidn,
  lua5_5,
  pcre2,
  sqlite,
  perl,
  pkg-config,
  expect,
  less,
  bzip2,
  gmp,
  openssl,
  autoreconfHook,
  texinfo,
  fetchpatch,
  openssh,
  git,
  host,
  net-tools,
  valgrind,
  callPackage,
  runCommand,
}:

let
  lua = lua5_5;
  perlVersion = lib.getVersion perl;
  mkTesterBin =
    finalAttrs:
    finalAttrs.finalPackage.overrideAttrs {
      pname = "monotone-tester";
      buildPhase = "make -j $NIX_CORES test/bin/tester";
      installPhase = ''
        mkdir -p "$out/bin";
        cp test/bin/tester "$out/bin"
      '';
    };
  mkPackageTest =
    kind: finalAttrs: enableValgrind:
    finalAttrs.finalPackage.overrideAttrs {
      pname = "monotone-test-${kind}${if enableValgrind then "-with-valgrind" else ""}";
      doCheck = true;
      nativeBuildInputs = finalAttrs.nativeBuildInputs ++ [
        finalAttrs.finalPackage
        openssh
        git
        host
        net-tools
        perl
      ];
      buildPhase = ''
        cp -iv ${finalAttrs.finalPackage}/bin/* .; 
        cp -iv ${mkTesterBin finalAttrs}/bin/* .; 
        touch mtn* test/bin/tester*

        patchShebangs extra/bin
        make extra/building/dump-test-logs.sh 
      '';
      installPhase = " head -vn 999999 test/work/*.log > $out; ";
      checkPhase = ''
        runHook preCheck

        mkdir test/work
        ${
          if enableValgrind then "${valgrind}/bin/valgrind " else ""
        }make test/${kind}.status -j $NIX_CORES 2>&1 |
          tee test/work/main-run-${kind}.log

        grep '^0$' test/${kind}.status || {
          head -vn 999999 test/work/*.log
          exit 1
        }

        runHook postCheck
      '';
      passthru.withValgrind = mkPackageTest kind finalAttrs true;
    };
in

assert perlVersion != "";

stdenv.mkDerivation (finalAttrs: {
  pname = "monotone";
  version = "1.2pre3";
  versionMajor = "1.2";

  strictDeps = true;
  __structuredAttrs = true;

  enableParallelBuilding = true;

  src = fetchurl {
    url = "http://monotone.ca/downloads/${
      finalAttrs.versionMajor or finalAttrs.version
    }/monotone-${finalAttrs.version}.tar.bz2";
    hash = "sha256-7Q4ncV//ZrtIQlKd1EvSvdK///gQZClH56eGMZD1Pzc=";
  };

  ## Upstream developer's mirror for easier access
  ## Could fetchmtn, but circular dependency
  #src = fetchFromGitHub {
  #  owner = "lapo-luchini";
  #  repo = "monotone";
  #  rev = "0472050ee4346b07c70529f2ff2ff43d8e53beed";
  #  hash = "sha256-EDqPe2NT3Hks1GLO4TGbt9Psw82QitwljYUOlV5IBwE=";
  #};

  patches = [ ];

  nativeBuildInputs = [
    pkg-config
    autoreconfHook
    texinfo
  ];
  buildInputs = [
    boost
    zlib
    botan3
    libidn
    lua
    pcre2
    sqlite
    expect
    openssl
    gmp
    bzip2
    perl
  ];

  postInstall = ''
    mkdir -p $out/share/monotone-${finalAttrs.version}
    cp -rv contrib/ $out/share/monotone-${finalAttrs.version}/contrib
    mkdir -p $out/${perl.libPrefix}/${perlVersion}
    cp -v contrib/Monotone.pm $out/${perl.libPrefix}/${perlVersion}

    patchShebangs "$out/share/monotone"
    patchShebangs "$out/share/monotone-${finalAttrs.version}"

    find "$out"/share/{doc/monotone,monotone-${finalAttrs.version}}/contrib/ -type f | xargs sed -e 's@! */usr/bin/@!/usr/bin/env @; s@! */bin/bash@!/usr/bin/env bash@' -i
  '';

  #doCheck = true; # some tests fail (and they take VERY long)

  passthru.tests = {
    basicEndToEnd =
      runCommand "monotone-test-end-to-end" { nativeBuildInputs = [ finalAttrs.finalPackage ]; }
        ''
          mkdir -p "$out/share/monotone-test/log/"
          target="$out/share/monotone-test/log/monotone-test-end-to-end.log"

          (
            export HOME="$PWD"
            set -x

            mtn genkey test@localhost

            mkdir a b c

            mtn -d :test1 db init
            mtn -d :test2 db init

            (
              cd a
              mtn -d :test1 -b test setup
              echo 123 > aaa
              mtn add aaa
              mtn ci -m 'add aaa'
              mtn log
            )

            (
              cd b
              mtn -d :test2 sync file:///$HOME/.monotone/databases/test1.mtn'?*'
              mtn -d :test2 co -r h:test -b test .
              mtn up
              echo 456 > bbb
              mtn add bbb
              mtn ci -m 'add bbb'
              mtn log
            )

            (
              cd a
              echo 789 > ccc
              mtn add ccc
              mtn ci -m 'add ccc'
              mtn log
            )

            (
              cd c
              mtn -d :test1 sync file:///$HOME/.monotone/databases/test2.mtn'?*'
              mtn -d :test1 merge -b test
              mtn -d :test1 co -r h:test -b test .
              mtn up
              mtn log
              cat aaa bbb ccc | xargs | grep '123 456 789'
            )

          ) 2>&1 | tee "$target"
        '';
    packageTest-tester = mkPackageTest "tester" finalAttrs false;
    packageTest-unit = mkPackageTest "unit" finalAttrs false;
    packageTest-func = mkPackageTest "func" finalAttrs false;
    packageTest-extra = mkPackageTest "extra" finalAttrs false;
  };

  meta = {
    description = "Free distributed version control system";
    homepage = "https://git.lapo.it/lapo/monotone";
    maintainers = [ lib.maintainers.raskin ];
    platforms = lib.platforms.unix;
    license = lib.licenses.gpl2Plus;
  };
})
