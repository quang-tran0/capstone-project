# write_run_info <file> <repo_dir> [extra lines]
#
# Records the conditions of a Vivado run next to its reports: place and route
# gives slightly different slack and LUT counts on another OS or machine
# (decision 0007), so every report folder says where its numbers came from.
# Sourced by hw/synth/run_ooc.tcl and hw/bd/build_system.tcl. No host name or
# user name is written; the Vivado report headers already carry the host.

proc run_info_try {script default} {
    if {[catch {uplevel 1 $script} result] || $result eq ""} {
        return $default
    }
    return [string trim $result]
}

proc run_info_os {} {
    global tcl_platform
    if {$tcl_platform(platform) eq "windows"} {
        # e.g. "Microsoft Windows [Version 10.0.26300.1234]"
        set ver [run_info_try {exec cmd /c ver} "Windows $tcl_platform(osVersion)"]
        return [string trim [regsub -all {\s+} $ver " "]]
    }
    set name [run_info_try {
        set f [open /etc/os-release]
        set text [read $f]
        close $f
        regexp -line {^PRETTY_NAME="?([^"]*)"?} $text -> pretty
        set pretty
    } $tcl_platform(os)]
    return "$name (kernel $tcl_platform(osVersion))"
}

proc run_info_cpu {} {
    global tcl_platform env
    if {$tcl_platform(platform) eq "windows"} {
        set model [run_info_try {exec powershell -NoProfile -Command \
            "(Get-CimInstance Win32_Processor | Select-Object -First 1).Name"} \
            [expr {[info exists env(PROCESSOR_IDENTIFIER)] ? $env(PROCESSOR_IDENTIFIER) : "unknown"}]]
        set n [expr {[info exists env(NUMBER_OF_PROCESSORS)] ? $env(NUMBER_OF_PROCESSORS) : "?"}]
    } else {
        set model [run_info_try {
            set f [open /proc/cpuinfo]
            set text [read $f]
            close $f
            regexp -line {^model name\s*:\s*(.*)$} $text -> m
            set m
        } unknown]
        set n [run_info_try {exec nproc} "?"]
    }
    return "$model, $n logical CPUs"
}

proc run_info_ram {} {
    global tcl_platform
    if {$tcl_platform(platform) eq "windows"} {
        set bytes [run_info_try {exec powershell -NoProfile -Command \
            "(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory"} ""]
    } else {
        set bytes [run_info_try {
            set f [open /proc/meminfo]
            set text [read $f]
            close $f
            regexp -line {^MemTotal:\s*(\d+)} $text -> kb
            expr {$kb * 1024}
        } ""]
    }
    if {![string is wide -strict $bytes]} { return unknown }
    return [format "%.1f GiB" [expr {$bytes / double(1 << 30)}]]
}

proc write_run_info {path repo_dir args} {
    global tcl_platform
    set commit [run_info_try {exec git -C $repo_dir rev-parse --short HEAD} unknown]
    # Uncommitted changes in the sources of the run make the commit alone insufficient.
    # The reports just written are left out: they always differ after a run.
    set dirty [run_info_try {exec git -C $repo_dir status --porcelain -- hw/rtl hw/synth hw/bd \
        :!hw/synth/reports} ""]
    set threads [run_info_try {get_param general.maxThreads} unknown]
    set f [open $path w]
    puts $f "# Conditions of this Vivado run (hw/synth/run_info.tcl, decision 0007)."
    puts $f "date:      [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S %z}]"
    puts $f "vivado:    [version -short] ($tcl_platform(os) $tcl_platform(machine))"
    puts $f "os:        [run_info_os]"
    puts $f "cpu:       [run_info_cpu]"
    puts $f "ram:       [run_info_ram]"
    puts $f "threads:   general.maxThreads = $threads"
    puts $f "commit:    $commit[expr {$dirty eq "" ? "" : " + uncommitted changes in hw/"}]"
    foreach line $args { puts $f $line }
    close $f
}
