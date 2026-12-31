{
  lib,
  fetchurl,
  runCommand,
  writeShellApplication,
  xorriso,
  dos2unix,
  qemu_kvm,
  OVMF,
  socat,
  coreutils,
  gnugrep,

  # Tunables (the NixOS module sets these through .override).
  memory ? 4096, # MiB
  cpus ? 2,
  vendorIds ? [ "214e" ], # USB vendor IDs handed to the VM
  usbSlots ? 1, # devices per vendor ID that can be attached at once
  windowsIso ? null, # runtime path; not copied into the store
  # Generic Windows 10/11 Pro install key (selects the edition, doesn't activate).
  # Set to null for single-edition ISOs such as Enterprise Evaluation.
  productKey ? "VK7JG-NPHTM-C97JM-9MPGT-3V66T",
  installerArgs ? "/S", # silent-install flags for the X1 Control Panel setup
  guestUser ? "swiftpoint",
  guestPassword ? "swiftpoint",
}:
let
  source = lib.importJSON ./source.json;

  installer = fetchurl {
    # Store path names can't contain spaces or '%'.
    name = "swiftpoint-x1-control-panel-setup-${source.version}.exe";
    url = lib.replaceStrings [ " " ] [ "%20" ] source.url;
    inherit (source) hash;
  };

  productKeyXml = lib.optionalString (productKey != null) ''
    <ProductKey>
      <Key>${productKey}</Key>
      <WillShowUI>OnError</WillShowUI>
    </ProductKey>
  '';

  # Second CD for the install: autounattend.xml, the installer and the
  # first-logon script. Its store path doubles as the base-image recipe ID.
  setupIso =
    runCommand "swiftpoint-firmware-vm-setup-${source.version}.iso"
      {
        nativeBuildInputs = [
          xorriso
          dos2unix
        ];
        inherit productKeyXml;
      }
      ''
        mkdir root
        cp ${installer} root/X1Setup.exe

        substitute ${./autounattend.xml} root/autounattend.xml \
          --replace-fail '<!--PRODUCTKEY-->' "$productKeyXml" \
          --replace-fail '@username@' ${lib.escapeShellArg guestUser} \
          --replace-fail '@password@' ${lib.escapeShellArg guestPassword}

        substitute ${./swp-setup.cmd} root/swp-setup.cmd \
          --replace-fail '@installerArgs@' ${lib.escapeShellArg installerArgs}

        unix2dos -q root/autounattend.xml root/swp-setup.cmd
        xorriso -as mkisofs -quiet -J -R -V SWPSETUP -o "$out" root
      '';

  usbArgs = lib.concatMapStringsSep " " (
    id:
    lib.concatStringsSep " " (lib.genList (_: "-device usb-host,bus=xhci.0,vendorid=0x${id}") usbSlots)
  ) vendorIds;

  ovmf = "${OVMF.fd}/FV";
in
writeShellApplication {
  name = "swiftpoint-firmware-vm";
  runtimeInputs = [
    qemu_kvm
    socat
    coreutils
    gnugrep
  ];
  passthru = { inherit installer setupIso source; };
  # QEMU arguments are full of commas; that's not an array-separator mistake.
  excludeShellChecks = [ "SC2054" ];

  text = ''
    cache="''${XDG_CACHE_HOME:-$HOME/.cache}/swiftpoint-firmware-vm"
    recipe=${setupIso}
    iso="''${SWIFTPOINT_WINDOWS_ISO:-${lib.optionalString (windowsIso != null) windowsIso}}"
    rebuild=0
    offline=0

    usage() {
      cat <<EOF
    Usage: swiftpoint-firmware-vm [--iso PATH] [--offline] [--rebuild] [--purge]

    Starts a throwaway Windows VM with the Swiftpoint X1 Control Panel installed
    and Swiftpoint USB devices passed through. Everything you do inside it is
    discarded when the window closes.

      --iso PATH   Windows 10/11 ISO, needed for the one-time base install
                   (or set SWIFTPOINT_WINDOWS_ISO)
      --offline    no network inside the VM
      --rebuild    reinstall the base image
      --purge      delete the cached base image and exit
    EOF
    }

    die() {
      echo "swiftpoint-firmware-vm: $*" >&2
      exit 1
    }

    while [ $# -gt 0 ]; do
      case "$1" in
        --iso) iso="$2"; shift 2 ;;
        --offline) offline=1; shift ;;
        --rebuild) rebuild=1; shift ;;
        --purge) rm -rf "$cache"; echo "Removed $cache"; exit 0 ;;
        -h | --help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
      esac
    done

    [ -w /dev/kvm ] || die "/dev/kvm isn't writable for you; add yourself to the kvm group"
    mkdir -p "$cache"

    common=(
      -name "Swiftpoint firmware updater"
      -enable-kvm -machine q35 -cpu host -m ${toString memory} -smp ${toString cpus}
      -drive if=pflash,format=raw,readonly=on,file=${ovmf}/OVMF_CODE.fd
      -device ahci,id=ahci
      -device qemu-xhci,id=xhci
      -device usb-tablet,bus=xhci.0
    )

    build_base() {
      [ -n "$iso" ] || die "the base image needs a one-time Windows install; pass --iso /path/to/windows.iso"
      [ -r "$iso" ] || die "can't read $iso"

      local disk="$cache/base.qcow2.partial"
      local vars="$cache/vars.fd.partial"
      local serial="$cache/install-serial.log"
      local monitor="$cache/install-monitor.sock"
      rm -f "$disk" "$vars" "$serial" "$monitor"

      qemu-img create -q -f qcow2 "$disk" 48G
      install -m 644 ${ovmf}/OVMF_VARS.fd "$vars"

      echo "Installing Windows and the X1 Control Panel. This takes 15-30 minutes"
      echo "and needs no input; the window closes by itself when it's done."

      qemu-system-x86_64 "''${common[@]}" \
        -drive if=pflash,format=raw,file="$vars" \
        -drive id=disk,if=none,format=qcow2,file="$disk" \
        -device ide-hd,drive=disk,bus=ahci.0,bootindex=0 \
        -drive id=win,if=none,media=cdrom,readonly=on,file="$iso" \
        -device ide-cd,drive=win,bus=ahci.1,bootindex=1 \
        -drive id=setup,if=none,media=cdrom,readonly=on,file="$recipe" \
        -device ide-cd,drive=setup,bus=ahci.2 \
        -nic none \
        -serial file:"$serial" \
        -monitor unix:"$monitor",server=on,wait=off &
      local pid=$!

      # Get past the ISO's "Press any key to boot from CD or DVD" prompt.
      for _ in $(seq 20); do
        sleep 1
        echo "sendkey ret" | timeout 2 socat - UNIX-CONNECT:"$monitor" >/dev/null 2>&1 || true
      done

      wait "$pid" || true
      rm -f "$monitor"

      if grep -q SWP_READY "$serial" 2>/dev/null; then
        mv "$disk" "$cache/base.qcow2"
        mv "$vars" "$cache/vars.fd"
        echo "$recipe" >"$cache/base.stamp"
      else
        rm -f "$disk" "$vars"
        die "the install didn't finish (window closed early?); run again to retry"
      fi
    }

    if [ "$rebuild" = 1 ] || [ ! -f "$cache/base.qcow2" ] ||
      [ "$(cat "$cache/base.stamp" 2>/dev/null)" != "$recipe" ]; then
      build_base
    fi

    session=$(mktemp -d "$cache/session.XXXXXX")
    trap 'rm -rf "$session"' EXIT

    qemu-img create -q -f qcow2 -b "$cache/base.qcow2" -F qcow2 "$session/disk.qcow2"
    install -m 644 "$cache/vars.fd" "$session/vars.fd"

    if [ "$offline" = 1 ]; then
      net=(-nic none)
    else
      net=(-nic user,model=e1000e)
    fi

    # shellcheck disable=SC2206
    usb=(${usbArgs})

    cat <<EOF
    Swiftpoint devices are handed to Windows while the VM runs, so they stop
    working on this machine. Use another mouse or the keyboard here.
    Close the VM window (or shut Windows down) when you're done.
    EOF

    qemu-system-x86_64 "''${common[@]}" \
      -drive if=pflash,format=raw,file="$session/vars.fd" \
      -drive id=disk,if=none,format=qcow2,file="$session/disk.qcow2" \
      -device ide-hd,drive=disk,bus=ahci.0,bootindex=0 \
      "''${net[@]}" \
      "''${usb[@]}"
  '';

  meta = {
    description = "Throwaway Windows VM for updating Swiftpoint mouse firmware";
    mainProgram = "swiftpoint-firmware-vm";
    platforms = [ "x86_64-linux" ];
  };
}
