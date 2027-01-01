{
  description = "X1 Control Panel software for Swiftpoint mouse products.";

  outputs =
    { self, ... }@args:
    let
      pins = (import ./.tack) { overrides = args.tackOverrides or { }; };
      inputs = pins // {
        self = self // {
          inputs = pins;
        };
      };
    in
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [ ];
      systems = [ "x86_64-linux" ];

      perSystem =
        {
          config,
          self',
          inputs',
          pkgs,
          system,
          ...
        }:
        let
          name = "Swiftpoint X1 Control Panel";
        in
        {
          packages = {
            default = self'.packages.x1-control-panel;
            x1-control-panel = pkgs.callPackage ./packages/x1-control-panel { inherit name; };
            swiftpoint-firmware-vm = pkgs.callPackage ./packages/swiftpoint-firmware-vm { };
          };

          apps.default = {
            type = "app";
            program = "\"${config.packages.default}/${name}\"";
          };
        };
      flake = {
        nixosModules.swiftpoint-firmware-vm = import ./modules/swiftpoint-firmware-vm.nix self;
      };
    };
}
