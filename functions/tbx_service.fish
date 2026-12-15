function _tbx_service_usage
    echo "Start or stop a systemd user service inside a versioned toolbox container.
Syntax:
    tbx_service start [-b/--base <base>] <service> <cmd...>
    tbx_service stop <service> <cmd...>
Options:
    -b/--base <base>: Base container name (default: agent).
    -h/--help: Show this help doc."
end

function _tbx_service_runtime_dir
    if set -q XDG_RUNTIME_DIR; and test -n "$XDG_RUNTIME_DIR"
        echo "$XDG_RUNTIME_DIR"
    else
        echo "/run/user/"(id -u)
    end
end

function _tbx_service_path
    # Mirror the container image's tool PATH for non-interactive 'toolbox run'
    # invocations launched from systemd user services.
    string join : \
        "$HOME/.gemini/antigravity-cli/bin" \
        "$HOME/go/bin" \
        "$HOME/.cargo/bin" \
        "$HOME/.local/bin" \
        /usr/local/cargo/bin \
        /usr/local/go/bin \
        /opt/venv/bin \
        /usr/local/bin \
        /usr/bin \
        /usr/lib/jvm/java-25-openjdk/bin
end

function _tbx_service_start
    argparse -s h/help 'b/base=' -- $argv
    or return 1
    if set -q _flag_help
        _tbx_service_usage
        return 0
    end
    if test (count $argv) -lt 2
        echo (set_color $fish_color_error)"Error: 'start' requires <service> and <cmd...>."(set_color normal) >&2
        _tbx_service_usage >&2
        return 1
    end

    set -l base agent
    set -q _flag_base; and set base $_flag_base
    if test -z "$base"
        echo (set_color $fish_color_error)"Error: --base must not be empty."(set_color normal) >&2
        return 1
    end

    set -l service $argv[1]
    if test -z "$service"; or string match -q '*/*' -- "$service"
        echo (set_color $fish_color_error)"Error: invalid service name '$service'."(set_color normal) >&2
        return 1
    end

    set -l container (tbx version "$base")
    or return $status
    if test -z "$container"
        echo (set_color $fish_color_error)"Error: could not resolve container for base '$base'."(set_color normal) >&2
        return 1
    end

    set -l runtime_dir (_tbx_service_runtime_dir)
    printf '%s\n' "$container" >"$runtime_dir/$service-container"
    or return 1

    set -l svc_path (_tbx_service_path)
    exec /usr/bin/toolbox run -c "$container" /usr/bin/env "PATH=$svc_path" $argv[2..]
end

function _tbx_service_stop
    argparse -s h/help -- $argv
    or return 1
    if set -q _flag_help
        _tbx_service_usage
        return 0
    end
    if test (count $argv) -lt 2
        echo (set_color $fish_color_error)"Error: 'stop' requires <service> and <cmd...>."(set_color normal) >&2
        _tbx_service_usage >&2
        return 1
    end

    set -l service $argv[1]
    if test -z "$service"; or string match -q '*/*' -- "$service"
        echo (set_color $fish_color_error)"Error: invalid service name '$service'."(set_color normal) >&2
        return 1
    end

    set -l runtime_dir (_tbx_service_runtime_dir)
    set -l state_file "$runtime_dir/$service-container"
    test -s "$state_file"
    or return 0

    set -l container (string trim -- (cat "$state_file"))
    set -l rc 0
    if test -n "$container"; and contains -- "$container" (podman ps --format '{{.Names}}')
        set -l svc_path (_tbx_service_path)
        /usr/bin/toolbox run -c "$container" /usr/bin/env "PATH=$svc_path" $argv[2..]
        set rc $status
    end
    if test "$rc" -eq 0
        command rm -f "$state_file"
    end
    return $rc
end

function tbx_service --description 'Start or stop a systemd user service inside a toolbox container'
    set -l sub $argv[1]
    if test -z "$sub"
        echo (set_color $fish_color_error)"Error: a sub-command is required."(set_color normal) >&2
        _tbx_service_usage >&2
        return 1
    end
    switch "$sub"
        case start
            _tbx_service_start $argv[2..]
        case stop
            _tbx_service_stop $argv[2..]
        case -h --help
            _tbx_service_usage
        case '*'
            echo (set_color $fish_color_error)"Error: unknown sub-command '$sub'."(set_color normal) >&2
            _tbx_service_usage >&2
            return 1
    end
end
