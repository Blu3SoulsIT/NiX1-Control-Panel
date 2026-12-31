{
  name,
  lib,
  stdenv,
  fetchurl,
  makeDesktopItem,
  makeWrapper,
  copyDesktopItems,
  autoPatchelfHook,
  rsync,

  dbus,
  fontconfig,
  freetype,
  glib,
  keyutils,
  libdrm,
  libGL,
  libusb1,
  libx11,
  libxcb,
  libxext,
  libxkbcommon,
  libxrender,
  llvmPackages_20,
  udev,
  vulkan-loader,
  wayland,
  zlib,
  zstd,
}:
let
  # Written by ./update.sh
  source = lib.importJSON ./source.json;
in
stdenv.mkDerivation {
  pname = name;
  inherit (source) version;

  src = fetchurl {
    # Store path names can't contain the spaces from the original file name.
    name = "swiftpoint-x1-control-panel-${source.version}.tar.xz";
    inherit (source) url hash;
  };

  dontBuild = true;

  nativeBuildInputs = [
    copyDesktopItems
    autoPatchelfHook
    makeWrapper
    rsync
  ];

  # Qt 6, OpenSSL 3, ICU and Kerberos are bundled with the app in lib/ and
  # plugins/, so only the libraries it expects from the system are listed here.
  buildInputs = [
    dbus
    fontconfig
    freetype
    glib
    keyutils
    libdrm
    libGL
    libusb1
    libx11
    libxcb
    libxext
    libxkbcommon
    libxrender
    llvmPackages_20.libcxx
    (lib.getLib stdenv.cc.cc)
    udev
    wayland
    zlib
    zstd
  ];

  # Libraries that Qt opens at runtime, which autoPatchelf can't detect.
  appendRunpaths = [
    "${placeholder "out"}/lib"
    (lib.makeLibraryPath [
      dbus
      libGL
      libx11
      vulkan-loader
      wayland
    ])
  ];

  installPhase = ''
    runHook preInstall

    rsync -ra --no-links --mkpath . $out
    chmod +x "$out/${name}"

    # The bundled libxkbcommon looks for keyboard layouts in /usr/share, which
    # NixOS doesn't have. Without it, autoPatchelf uses the one from nixpkgs.
    rm -f $out/lib/libxkbcommon.so* $out/lib/libxkbcommon-x11.so*

    # Only needed for GTK theming, and would pull in all of GTK 3.
    rm -f $out/plugins/platformthemes/libqgtk3.so

    # Keep the bundled Qt from loading plugins of the system's Qt.
    makeWrapper "$out/${name}" "$out/bin/${name}" --unset QT_PLUGIN_PATH

    rsync -a --mkpath ./*.rules $out/etc/udev/rules.d/

    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = name;
      exec = "\"${name}\"";
      # The archive has no icon since 3.2; this one comes from the icon theme.
      icon = "input-mouse";
      genericName = "X1 Control Panel by Swiftpoint";
      desktopName = name;
      categories = [ "Utility" ];
      keywords = [
        "x1"
        "swiftpoint"
        "mouse"
      ];
    })
  ];

  meta = {
    description = "X1 Control Panel by Swiftpoint";
    homepage = "https://www.swiftpoint.com";
    license = (import ./license.nix);
  };
}
