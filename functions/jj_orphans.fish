function _jj_orphans_usage
    echo "List orphan heads (mutable heads not in @'s stack) and label each one by test-rebasing it.
Syntax: jj_orphans [-h/--help] [bookmark]
Args:
    -h/--help: Show the help doc.
    bookmark: The target to test-rebase onto. Defaults to 'dev' if it exists,
        then 'main', then 'trunk()'.
Labels:
    empty: Its changes are already in the target. Usually safe to abandon.
    conflicted: The target changed the same lines differently. Review it by hand.
    conflicted*: It was already conflicted before the test rebase. Review it by hand.
    unique: It has changes not in the target. Keep it (or abandon on purpose).
    stacked: It is built on unmerged commits under @, so it is not tested.
    error: The test rebase failed. Inspect it by hand.
The test rebase duplicates each orphan's own commits onto the target, inspects
the copies, and abandons them. The orphans themselves and @ are not modified."
end

function _jj_orphans_jj
    # The working copy is snapshotted once up front; every later call skips the
    # snapshot so that edits made while this runs can never change @ (which
    # would make @ look like a new test copy and get it abandoned).
    jj --ignore-working-copy $argv
end

function _jj_orphans_commit_ids --argument-names revset
    _jj_orphans_jj log -r "$revset" --no-graph -T 'commit_id ++ "\n"'
end

function jj_orphans --description 'List orphan heads and label them empty/conflicted/unique after a test rebase'
    argparse h/help -- $argv
    or return 1
    if set -q _flag_help
        _jj_orphans_usage
        return 0
    end

    # Also snapshots the working copy, so @ is up to date for the queries below.
    jj log -r @ --no-graph -T "" >/dev/null 2>&1
    or begin
        echo (set_color $fish_color_error)"Error: The current directory is not a Jujutsu repository."(set_color normal) >&2
        return 1
    end

    set -l target
    if set -q argv[1]
        set target $argv[1]
    else
        for candidate in dev main 'trunk()'
            if _jj_orphans_jj log -r "$candidate" --no-graph -T "" >/dev/null 2>&1
                set target $candidate
                break
            end
        end
    end
    set -l target_ids (_jj_orphans_commit_ids "$target" 2>/dev/null)
    if test (count $target_ids) -ne 1
        echo (set_color $fish_color_error)"Error: '$target' must resolve to exactly one revision."(set_color normal) >&2
        return 1
    end

    # `~ @::` (not just `~ @`) so that, after `jj edit` to an older commit, @'s
    # own descendants are not reported as orphans.
    set -l heads (_jj_orphans_commit_ids 'heads(mutable()) ~ @::')
    or return 1
    if test (count $heads) -eq 0
        echo (set_color green)"No orphan heads found."(set_color normal)
        return 0
    end

    echo "Test-rebasing "(count $heads)" orphan head(s) onto "(set_color -o -i -u cyan)"$target"(set_color normal)"..."
    for head in $heads
        # The orphan's own commits: those not already in the target or under @.
        set -l own (_jj_orphans_commit_ids "::$head ~ ::($target_ids | @)")
        or return 1
        if test (count $own) -eq 0
            continue
        end
        set -l own_revset (string join '|' $own)

        set -l label error
        set -l color $fish_color_error
        set -l stacked (_jj_orphans_commit_ids "parents($own_revset) ~ ($own_revset) ~ ::$target_ids")
        or return 1
        if test (count $stacked) -gt 0
            # Some parent (a root's parent or a merge's other parent) is unmerged
            # work under @. Rebasing onto the target alone would drop it, so any
            # label would be misleading.
            set label stacked
            set color brblack
        else
            # Copies of the own commits land among the target's descendants, so
            # the ones that are new after `jj duplicate` are exactly the copies.
            # Merge parents already in the target are dropped by `jj duplicate`,
            # which is harmless since their changes are in the target anyway.
            set -l before (_jj_orphans_commit_ids "$target_ids+::")
            or return 1
            if not _jj_orphans_jj duplicate -r $own_revset -o $target_ids >/dev/null 2>&1
                echo (set_color $fish_color_error)"Error: Failed to duplicate $head onto $target."(set_color normal) >&2
                return 1
            end
            set -l after (_jj_orphans_commit_ids "$target_ids+:: ~ ::@")
            or begin
                echo (set_color $fish_color_error)"Error: Failed to locate the test copies of $head. Remove them by hand: jj log -r '$target_ids+::'"(set_color normal) >&2
                return 1
            end
            set -l copies
            for id in $after
                contains -- $id $before; or set -a copies $id
            end
            if test (count $copies) -ne (count $own)
                echo (set_color $fish_color_error)"Error: Expected "(count $own)" test copies of $head but found "(count $copies)"; not abandoning them: $copies"(set_color normal) >&2
                return 1
            end
            set -l copies_revset (string join '|' $copies)

            set -l conflicted (_jj_orphans_jj log -r "($copies_revset) & conflicts()" --no-graph -T commit_id)
            and set -l preconflicted (_jj_orphans_jj log -r "($own_revset) & conflicts()" --no-graph -T commit_id)
            and set -l changed (_jj_orphans_jj diff --from $target_ids --to "heads($copies_revset)" --name-only)
            if test $status -ne 0
                # Keep the `error` label: a failed query must never read as `empty`.
            else if test -n "$preconflicted"
                set label 'conflicted*'
                set color red
            else if test -n "$conflicted"
                set label conflicted
                set color red
            else if test (count $changed) -eq 0
                set label empty
                set color green
            else
                set label unique
                set color yellow
            end

            _jj_orphans_jj abandon $copies >/dev/null 2>&1
            or echo (set_color $fish_color_error)"Error: Failed to abandon test copies: $copies"(set_color normal) >&2
        end

        set_color $color
        printf '%-12s' $label
        set_color normal
        _jj_orphans_jj log -r $head --no-graph -T 'change_id.shortest(8) ++ " " ++ commit_id.shortest(8) ++ " " ++ committer.timestamp().format("%Y-%m-%d") ++ " " ++ if(local_bookmarks, local_bookmarks.join(" ") ++ " ") ++ if(description, description.first_line(), "(no description set)") ++ " [" ++ '(count $own)' ++ " commit(s)]\n"'
    end
end
