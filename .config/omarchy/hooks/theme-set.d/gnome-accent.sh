#!/bin/bash
# GTK/libadwaita accent: cool mineral ash (slate) for Anik, GNOME blue otherwise.
if [[ $1 == "anik" ]]; then
  gsettings set org.gnome.desktop.interface accent-color slate
else
  gsettings set org.gnome.desktop.interface accent-color blue
fi
