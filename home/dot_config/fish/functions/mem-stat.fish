function mem-stat --description 'Where memory is: RAM, zram, swap, /tmp and the top apps: mem-stat [N], mem-stat --where [N] (sudo)'
    # python3 -I: nothing from the current directory or the environment is imported
    /usr/bin/python3 -I ~/.local/bin/mem-stat-report $argv
end
