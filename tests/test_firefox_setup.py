#!/usr/bin/env python3
import sys
import os

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..'))

from Builder.managers.custom_apps.firefox import FirefoxConfigurer

if __name__ == "__main__":
    # This is a manual integration check: it configures a real Firefox profile.
    firefox = FirefoxConfigurer(
        darkreader=True,
        ublock=True,
        twp=True,
        unpaywall=True,
        vot=True,
    )
    firefox.setup()
