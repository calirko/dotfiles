# dotfiles

This is my setup for Arch Linux and Hyprland.

To install it, clone the repo with `git clone https://github.com/calirko/dotfiles ~/.dotfiles`, go into the folder and run `bash install.sh`. The installer links the configs into `~/.config/`, so any change you make in the repo applies right away. It also installs the packages listed in `woof.json` using `yay`. If you only want the configs, run `bash install.sh --skip-packages` instead.

To undo it, run `bash uninstall.sh` from the same folder. This removes the links and asks if you want to restore any backups of your old configs.
