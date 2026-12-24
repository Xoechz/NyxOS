{ inputs, ... }: {
  flake-file.inputs.bezboard = {
    url = "git+ssh://git@github.com/Xoechz/BezBoard.git";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # System Module bezboard: serve BezBoard over LAN-only HTTPS with local DNS on NixPi
  flake.modules.nixos.bezboard = { config, lanDomain, ... }:
    let
      host = "bezboard.${lanDomain}";
    in
    {
      imports = [ inputs.bezboard.nixosModules.app ];

      services.bezboard = {
        enable = true;
        clientIdFile = "/etc/bezboard/google-client-id";
        clientSecretFile = "/etc/bezboard/google-client-secret";
      };

      systemd.tmpfiles.rules = [
        "d /etc/bezboard 0700 root root -"
        "z ${config.services.bezboard.clientIdFile} 0600 root root -"
        "z ${config.services.bezboard.clientSecretFile} 0600 root root -"
      ];

      services.blocky.settings.customDNS.mapping.${host} = "192.168.0.10";
      services.nginx.virtualHosts.${host} = {
        onlySSL = true;
        useACMEHost = lanDomain;
        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString config.services.bezboard.port}";
          extraConfig = ''
            allow 192.168.0.0/24;
            deny all;
            proxy_set_header Host ${host};
            proxy_set_header X-Forwarded-Proto https;
            # Keep OAuth authorization codes out of access logs.
            access_log off;
          '';
        };
      };
    };
}
