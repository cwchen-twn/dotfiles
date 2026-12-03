# Managed by chezmoi. Completions for claude-as: main, --default and the ~/.claude-<profile> names.
function __claude_as_profiles
    echo main
    for d in $HOME/.claude-*
        test -d $d; and string replace -- "$HOME/.claude-" "" $d
    end
end

complete -c claude-as -f
complete -c claude-as -s h -l help -d "Show usage"
complete -c claude-as -n "not __fish_seen_subcommand_from --default; and test (count (commandline -opc)) -eq 1" -l default -d "Make an account the default"
complete -c claude-as -n "test (count (commandline -opc)) -eq 1; and not string match -q -- '-*' (commandline -ct)" -a "(__claude_as_profiles)" -d Account
complete -c claude-as -n "test (count (commandline -opc)) -eq 2; and test (commandline -opc)[2] = --default" -a "(__claude_as_profiles)" -d Account
