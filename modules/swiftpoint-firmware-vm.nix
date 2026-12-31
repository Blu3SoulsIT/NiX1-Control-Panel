self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.swiftpoint-firmware-vm;
  vendorIds = [
    "214e" # Device.
    "15a2" # Device during update.
  ]
  ++ cfg.extraVendorIds;

  finalPackage = cfg.package.override {
    inherit vendorIds;
    inherit (cfg)
      memory
      cpus
      usbSlots
      windowsIso
      productKey
      installerArgs
      ;
  };

  # 70- so uaccess is applied by systemd's 73-seat-late.rules;
  # services.udev.extraRules lands in 99-local.rules, which is too late.
  udevRules = pkgs.writeTextFile {
    name = "swiftpoint-firmware-vm-udev-rules";
    destination = "/etc/udev/rules.d/70-swiftpoint-firmware-vm.rules";
    text = lib.concatMapStrings (
      id: ''SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="${id}", TAG+="uaccess"'' + "\n"
    ) vendorIds;
  };
in
{
  options.programs.swiftpoint-firmware-vm = {
    enable = lib.mkEnableOption "the throwaway Windows VM for Swiftpoint firmware updates";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../packages/swiftpoint-firmware-vm/default.nix { };
      defaultText = lib.literalExpression "pkgs.callPackage ../packages/swiftpoint-firmware-vm/default.nix { }";
      description = "The launcher package; the options below are applied with `.override`.";
    };

    windowsIso = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/home/alice/Downloads/Win11_24H2_English_x64.iso";
      description = ''
        Path to a Windows 10/11 ISO, read at runtime for the one-time base
        install. A string, so the ISO isn't copied into the Nix store.
      '';
    };

    productKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "VK7JG-NPHTM-C97JM-9MPGT-3V66T";
      description = ''
        Key used only to pick the edition on multi-edition ISOs (the default is
        Microsoft's generic Pro install key, which doesn't activate Windows).
        Set to null for single-edition ISOs such as Enterprise Evaluation.
      '';
    };

    installerArgs = lib.mkOption {
      type = lib.types.str;
      default = "/S";
      description = "Silent-install flags for the X1 Control Panel setup executable.";
    };

    memory = lib.mkOption {
      type = lib.types.ints.positive;
      default = 4096;
      description = "VM memory in MiB.";
    };

    cpus = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2;
      description = "Number of virtual CPUs.";
    };

    usbSlots = lib.mkOption {
      type = lib.types.ints.positive;
      default = 1;
      description = "How many devices per vendor ID can be attached to the VM at once.";
    };

    extraVendorIds = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[0-9a-f]{4}");
      default = [ ];
      example = [ "1915" ];
      description = ''
        Extra USB vendor IDs to pass through, for example a bootloader that
        enumerates under the chip vendor's ID instead of Swiftpoint's (214e).
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ finalPackage ];
    services.udev.packages = [ udevRules ];
  };
}
