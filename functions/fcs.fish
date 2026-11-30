function _fcs_usage
    echo "Fuzzy-find a directory with tv and cd into it using cs.
Syntax: fcs [-h/--help] [dir]
Args:
    -h/--help: Show the help doc.
    dir: The base directory (default .) under which to search."
end

function fcs --description 'Fuzzy-find a directory with tv and cd into it'
    argparse --max-args=1 h/help -- $argv
    or return 1
    if set -q _flag_help
        _fcs_usage
        return 0
    end

    set -l base .
    if set -q argv[1]
        set base $argv[1]
    end

    set -l dir (tv dirs -- $base)
    or return
    test -n "$dir[1]"
    or return

    set -l target
    if string match -q '/*' -- $dir[1]
        set target (path normalize -- $dir[1])
    else
        set target (path normalize -- "$base/$dir[1]")
    end

    history append -- "cs "(string escape -- $target)
    cs -- $target
end
