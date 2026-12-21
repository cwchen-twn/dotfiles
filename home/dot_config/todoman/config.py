# Managed by chezmoi (Linux desktops). todoman (`todo`, from mise) adds and completes tasks in the lists the desktop
# monitor's to-do window reads. vdirsyncer syncs them with the CalDAV server (~/.config/vdirsyncer/config).
path = "~/.local/share/calendars/*"
# The list `todo new` adds to: the phone's To-do list, so a task added here shows on the phone after the next sync.
# todoman names a list by its displayname file (written by vdirsyncer metasync), not by its folder (todo).
default_list = "To-do"
# No due date unless --due is given: todoman's default (tomorrow) would show a task as due, not under Someday.
default_due = 0
