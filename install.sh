#!/bin/bash

setfont cyr-sun16
clear

echo """
                          ▄▀▄     ▄▀▄           ▄▄▄▄▄
                         ▄█░░▀▀▀▀▀░░█▄         █░▄▄░░█
                     ▄▄  █░░░░░░░░░░░█  ▄▄    █░█  █▄█
                    █▄▄█ █░░▀░░┬░░▀░░█ █▄▄█  █░█   
███╗░░░███╗███████╗░█████╗░░██╗░░░░░░░██╗██████╗░░█████╗░██╗░░██╗
████╗░████║██╔════╝██╔══██╗░██║░░██╗░░██║██╔══██╗██╔══██╗██║░░██║
██╔████╔██║█████╗░░██║░░██║░╚██╗████╗██╔╝██████╔╝██║░░╚═╝███████║
██║╚██╔╝██║██╔══╝░░██║░░██║░░████╔═████║░██╔══██╗██║░░██╗██╔══██║
██║░╚═╝░██║███████╗╚█████╔╝░░╚██╔╝░╚██╔╝░██║░░██║╚█████╔╝██║░░██║
╚═╝░░░░░╚═╝╚══════╝░╚════╝░░░░╚═╝░░░╚═╝░░╚═╝░░╚═╝░╚════╝░╚═╝░░╚═╝
"""
echo
echo "Starting pre-install..." && sleep 2


##==> Initializing git submodules
#######################################################
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "Initializing git submodules..."
    if ! git submodule update --init --recursive; then
        echo "Error: Failed to initialize git submodules." >&2
        exit 1
    fi
else
    echo "Error: This directory is not a git repository. Please clone the project using git clone."
    exit 1
fi
#######################################################


##==> Installing basic dependencies for pacman
#######################################################
dependencies=(python python-pip)
for package in "${dependencies[@]}"; do
    if ! pacman -Q "$package" &> /dev/null; then
        if ! sudo pacman -S --needed "$package"; then
            echo "Error: Failed to install $package." >&2
            exit 1
        fi
    fi
done
#######################################################


##==> Installing python and dependencies for it
#######################################################
declare -a packages=(
	"inquirer"
	"loguru"
	"psutil"
	"colorama"
)

for package in "${packages[@]}"; do
    if ! pip show "$package" &> /dev/null; then
        if ! pip install "$package" --break-system-packages; then
            if [[ "$package" == "psutil" ]]; then
                echo "Warning: Failed to install optional Python package $package." >&2
            else
                echo "Error: Failed to install Python package $package." >&2
                exit 1
            fi
        fi
    fi
done
#######################################################


##==> Building the system
#######################################################
if python Builder/install.py; then
    VERSION=$(cat VERSION)
    VERSION_DIR="/usr/local/share/meowrch/users/$(whoami)"
    sudo mkdir -p "$VERSION_DIR"
    echo "$VERSION" | sudo tee "$VERSION_DIR/version" > /dev/null
    sudo chmod 444 "$VERSION_DIR/version"
    echo "Version set to $VERSION"

    read -r -p "Do you want to reboot? [y/N]: " _reboot_answer
    if [[ "$_reboot_answer" =~ ^[Yy] ]]; then
        sudo reboot
    fi
else
    echo "Installation failed."
    exit 1
fi
