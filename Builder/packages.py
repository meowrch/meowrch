from utils.schemes import DistributionPackages, PackageInfo, Packages

BASE = Packages(
	pacman=DistributionPackages(
		common=[  
			##==> Base tools and daemons
			###########################################
			"base-devel", "git", "networkmanager", "libnotify", "bluez", 
            "bluez-utils", "playerctl", "upower", "brightnessctl", 
			"udiskie", "xdg-desktop-portal-gtk", "xdg-desktop-portal",
            "mkinitcpio", "xorg-server-xvfb", "gobject-introspection",
            "power-profiles-daemon", "gvfs-mtp", "android-udev",

			##==> Audio
            ###########################################
            "pipewire-jack", "pipewire-alsa", "wireplumber", 
			"python-pyalsa", "pamixer", "pipewire", 
			"pipewire-pulse", "pipewire-audio", "sof-firmware",
            
			##==> CLI-Tools
			###########################################
            "jq", "fastfetch", "lsd", "bat", "micro", "sudo",
            "btop", "yazi", "starship", "openssh", "sshfs", 
            "wget", "neovim", "tmux", "ffmpeg", "cliphist",
            "tree", "bash-completion", "zsh", "zsh-syntax-highlighting", 
            "zsh-autosuggestions", "zsh-history-substring-search",
            "fish", "matugen", "socat",

			##==> GUI 
			###########################################
			"sddm", "plymouth", "firefox", "kitty", "blueman", "file-roller", "nemo", 
            "nemo-fileroller", "nemo-compare", "gvfs", "ffmpegthumbnailer", "imagemagick", 
            "vlc", "loupe", "qt5ct", "qt6ct", "qt5-graphicaleffects", 
            "qt5-svg", "qt5-multimedia", "qt5-quickcontrols2", "gst-plugins-good", 
            "redshift", "zenity", "polkit-gnome", "gnome-disk-utility","rofimoji",
            "satty", "rofi", "qalculate-gtk", "breeze", "breeze5", "adw-gtk-theme",
            
			##==> Fonts
            ###########################################
            "ttf-hack-nerd", "noto-fonts", "noto-fonts-cjk", 
			"noto-fonts-emoji", "noto-fonts-extra", "ttf-iosevka-nerd", 
			"ttf-jetbrains-mono", "ttf-jetbrains-mono-nerd", 
			"ttf-fira-code",
		],
		bspwm_packages=[
			"xorg-server", "bspwm", "sxhkd", "xorg-xinit", "xclip", "feh", 
			"wmname", "polybar", "xorg-xrandr", "xsettingsd", "clipnotify",
            "dunst", "xorg-xsetroot", "picom", "maim",
            # quickshell.sh reads _NET_WM_NAME and the screen geometry;
            # mewline-qs requires both on bspwm.
            "xorg-xprop", "xorg-xdpyinfo",
            # Control center OCR. The rest of the control center already has
            # its tools here: redshift in common, ffmpeg in common, maim and
            # xclip in this list, dunst above.
            "tesseract", "tesseract-data-eng", "tesseract-data-rus"
		],
		hyprland_packages=[
			"hyprland", "waybar", "hyprlock", "awww", "wl-clipboard",
            "xdg-desktop-portal-hyprland", "qt5-wayland", "qt6-wayland",
			"xdg-desktop-portal-wlr", "hypridle", "hyprpicker", "wlr-randr",
            "uwsm", "libnewt", "swaync", "wl-clip-persist", "grim", "slurp",
            # Control center: night light, screen recording and OCR.
            # wf-recorder, grim and slurp are shared with screenshots.
            "hyprsunset", "wf-recorder", "tesseract",
            "tesseract-data-eng", "tesseract-data-rus"
        ],
		niri_packages=[
			##==> Compositor and session (uwsm wraps niri like hyprland)
			###########################################
			"niri", "xwayland-satellite", "uwsm", "waybar", "qt5-wayland",
			"qt6-wayland",

			##==> Portals: gnome backend is required for screencasting,
			##==> niri implements the org.gnome.Mutter.ScreenCast API
			###########################################
			"xdg-desktop-portal-gnome",

			##==> Wallpaper / idle / lock / night light
			###########################################
			# hyprlock is the themed locker (same config as Hyprland);
			# screen-lock.sh falls back to swaylock only if it is installed.
			"awww", "wlr-randr", "hypridle", "hyprlock", "gammastep",

			##==> Capture and clipboard (wlroots-protocol based, works as-is)
			###########################################
			"grim", "slurp", "wf-recorder", "hyprpicker", "wl-clipboard",
			"wl-clip-persist", "swaync", "tesseract", "tesseract-data-eng",
			"tesseract-data-rus"
        ]
	),
	aur=DistributionPackages(
		common=[
            ##==> System
            ###########################################
            "meowrch-settings", "meowrch-tools", "update-grub",

			##==> GUI
            ###########################################
            "visual-studio-code-bin", "nemo-tags", "hotkeyhub-bin",
            "pwvucontrol",

            ##==> Customization: Themes, icons and cursors
            ###########################################
            "bibata-cursor-theme-bin", "tela-circle-icon-theme-dracula",
            "pawlette", "firefox-gnome-theme", "tg-config",

            ##==> CLI-Tools
            ###########################################
            "cava", "pokemon-colorscripts-git", "quickshell", "mewline-qs",
            "xdotool",

            ##==> Fonts
            ###########################################
            "ttf-meslo-nerd-font-powerlevel10k",
		],
		bspwm_packages=["xkb-switch", "betterlockscreen"],
		hyprland_packages=[
			"hyprprop", "grimblast-git"
		],
		niri_packages=[]
	)
)


CUSTOM = {
    "useful": {
        "timeshift": PackageInfo("A system restore utility for Linux", recommended=True)
	},
    "development": {
        "obsidian": PackageInfo("A powerful knowledge base that works on top of a local folder of plain text Markdown files", recommended=True),
        "postgresql": PackageInfo("Sophisticated object-relational DBMS", recommended=True),
        "pgadmin4-desktop": PackageInfo("The desktop user interface for pgAdmin", aur=True, recommended=True),
        "redis": PackageInfo("An in-memory database that persists on disk")
	},
    "social_media": {
		"telegram-desktop": PackageInfo("Popular messenger", recommended=True, selected=True),
        "discord": PackageInfo("Popular social platform", recommended=True),
		"vesktop": PackageInfo("Custom Discord client", recommended=True, aur=True)
	},
	"games": {
		"steam": PackageInfo("The best launcher for games", recommended=True, selected=True), 
		"gamemode": PackageInfo("Game optimization tool", recommended=True, selected=True), 
		"mangohud": PackageInfo("Displays metrics in running games"),
        "portproton": PackageInfo("Launcher for Windows games with good optimization", recommended=True, aur=True)
	},
    "wallpapers": {
        # Extras for meowrch-wallpaper. Photos work without any of them;
        # each package enables one more source in the wallpaper picker.
        "mpv": PackageInfo("Video playback engine used by mpvpaper and xwinwrap", recommended=True),
        "mpvpaper": PackageInfo("Video wallpapers on Wayland (the default video backend)", aur=True, recommended=True),
        "linux-wallpaperengine-git": PackageInfo("Plays Wallpaper Engine scenes from Steam workshop", aur=True, recommended=True),
        "neowall-bin": PackageInfo("GLSL shader wallpapers for Wayland and X11", aur=True),
        "xwinwrap-git": PackageInfo("Runs a video as the X11 background (bspwm fallback)", aur=True)
	},
    "entertainment": {
        "yandex-music": PackageInfo("Personal recommendations, selections for any occasion and new music", aur=True, recommended=True),
        "spotify": PackageInfo("A proprietary music streaming service", aur=True, recommended=True)
	},
    "graphics": {
        "artcraft-bin": PackageInfo("Exact copy of Adobe Photoshop, vibe-coded but honestly cool", aur=True, recommended=True),
        "vectorcraft-bin": PackageInfo("Exact copy of Adobe Illustrator, vibe-coded but honestly cool", aur=True, recommended=True),
        "krita": PackageInfo("Digital painting and illustration app", recommended=True),
        "inkscape": PackageInfo("Vector graphics editor", recommended=True),
        "gimp": PackageInfo("Powerful image editor"),
        "imagemagick": PackageInfo("Command-line image manipulation tools")
    },
    "office": {
        "wordcraft-bin": PackageInfo("Exact copy of Microsoft Word, vibe-coded but honestly cool", aur=True, recommended=True),
        "gridcraft-bin": PackageInfo("Exact copy of Microsoft Excel, vibe-coded but honestly cool", aur=True, recommended=True),
        "deckcraft-bin": PackageInfo("Exact copy of Microsoft PowerPoint, vibe-coded but honestly cool", aur=True, recommended=True),
        "libreoffice-fresh": PackageInfo("Comprehensive office suite for word processing, spreadsheets, and presentations"),
        "onlyoffice-bin": PackageInfo("Office suite that allows collaborative editing of documents", aur=True, recommended=True),
		"evince": PackageInfo("Document viewer", selected=True, recommended=True)
    }
}
