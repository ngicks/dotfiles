{ config, ... }:
{
  xdg.configFile."pman" = {
    source = ../../../config/pman;
    recursive = true;
  };
}
