function _expand_jj_bookmark_move --argument-names abbr_name
    set -l bookmark
    switch "$abbr_name"
        case jjbmm
            set bookmark main
        case jjbmd
            set bookmark dev
        case '*'
            return 1
    end

    set -l target "@-"
    set -l is_empty (command jj log --color=never --no-graph -r @ -T 'empty' 2>/dev/null)
    if test $status -eq 0; and test "$is_empty" = false
        set target "@"
    end

    echo "jj bookmark move $bookmark --to $target"
end
