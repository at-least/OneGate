/// What `one-gate reads` kept of strace's log of the gate below, in the repository /tmp/g/gate-é.
let recordedLogOfStrace = #"""
  5922  1798151335.086552 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5925  1798151335.087072 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "rev-parse", "--show-toplevel"], 0x557b6f810940 /* 48 vars */ <unfinished ...>
  5922  1798151335.087237 <... clone3 resumed>) = 5925
  5925  1798151335.087329 <... execve resumed>) = 0
  5925  1798151335.089968 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5925  1798151335.089994 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5925  1798151335.090044 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5922  1798151335.093886 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/one-gate.json", O_RDONLY|O_NONBLOCK) = 5</tmp/g/gate-\303\251/one-gate.json>
  5922  1798151335.094745 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5926  1798151335.096502 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "rev-parse", "--show-toplevel"], 0x557b6f810940 /* 48 vars */ <unfinished ...>
  5922  1798151335.097050 <... clone3 resumed>) = 5926
  5922  1798151335.097077 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/proc/self/oom_score_adj", O_WRONLY|O_CREAT|O_TRUNC, 0666 <unfinished ...>
  5926  1798151335.097092 <... execve resumed>) = 0
  5926  1798151335.098642 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5926  1798151335.098742 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5926  1798151335.098796 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5922  1798151335.104768 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5927  1798151335.114377 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], 0x557b6f80c340 /* 48 vars */ <unfinished ...>
  5922  1798151335.114582 <... clone3 resumed>) = 5927
  5927  1798151335.114723 <... execve resumed>) = 0
  5927  1798151335.115876 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5927  1798151335.115901 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5927  1798151335.115950 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5927  1798151335.116007 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5927  1798151335.116031 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/index", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/index>
  5927  1798151335.116069 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/info/exclude", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/info/exclude>
  5927  1798151335.116115 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".gitignore", O_RDONLY|O_NOFOLLOW) = 4</tmp/g/gate-\303\251/.gitignore>
  5927  1798151335.116134 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/src>
  5927  1798151335.116158 openat(AT_FDCWD</tmp/g/gate-\303\251>, "kit/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/kit>
  5922  1798151335.134343 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5928  1798151335.143676 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "rev-parse", "--absolute-git-dir"], 0x557b6f801860 /* 48 vars */ <unfinished ...>
  5922  1798151335.144346 <... clone3 resumed>) = 5928
  5928  1798151335.144486 <... execve resumed>) = 0
  5928  1798151335.146948 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5928  1798151335.148104 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5928  1798151335.148170 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5922  1798151335.153117 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.lock", O_RDWR|O_CREAT|O_CLOEXEC, 0644) = 5</tmp/g/gate-\303\251/.git/gate-run.lock>
  5922  1798151335.153162 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/10317063630620-5922-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 6</tmp/g/gate-\303\251/.git/gate-run.line/10317063630620-5922-0>
  5922  1798151335.159723 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 7</tmp/g/gate-\303\251/.git/gate-run.line>
  5922  1798151335.159816 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.holder", O_RDONLY|O_CLOEXEC) = 7</tmp/g/gate-\303\251/.git/gate-run.holder>
  5922  1798151335.162238 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.try.lock", O_RDWR|O_CREAT|O_CLOEXEC, 0644) = 7</tmp/g/gate-\303\251/.git/gate-run.try.lock>
  5922  1798151335.162320 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.try.line/10317072785016-5922-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 8</tmp/g/gate-\303\251/.git/gate-run.try.line/10317072785016-5922-0>
  5922  1798151335.163258 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.try.line", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 9</tmp/g/gate-\303\251/.git/gate-run.try.line>
  5922  1798151335.180407 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.try.holder", O_RDONLY|O_CLOEXEC) = -1 ENOENT (No such file or directory)
  5922  1798151335.181973 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/10317092422416-5922-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 7</tmp/g/gate-\303\251/.git/gate-run.line/10317092422416-5922-0>
  5922  1798151335.183820 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/10317094089209-5922-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 6</tmp/g/gate-\303\251/.git/gate-run.line/10317094089209-5922-0>
  5922  1798151335.184786 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/one-gate.json", O_RDONLY|O_NONBLOCK) = 7</tmp/g/gate-\303\251/one-gate.json>
  5922  1798151335.186819 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5929  1798151335.190087 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "rev-parse", "--show-toplevel"], 0x557b6f80c340 /* 48 vars */ <unfinished ...>
  5922  1798151335.190187 <... clone3 resumed>) = 5929
  5922  1798151335.190226 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/proc/self/oom_score_adj", O_WRONLY|O_CREAT|O_TRUNC, 0666 <unfinished ...>
  5929  1798151335.190254 <... execve resumed>) = 0
  5929  1798151335.194075 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5929  1798151335.194095 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5929  1798151335.194140 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5922  1798151335.201773 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5930  1798151335.202778 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], 0x557b6f801860 /* 48 vars */ <unfinished ...>
  5922  1798151335.202921 <... clone3 resumed>) = 5930
  5930  1798151335.204011 <... execve resumed>) = 0
  5930  1798151335.206539 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5930  1798151335.206571 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5930  1798151335.206638 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5930  1798151335.206704 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5930  1798151335.206738 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/index", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/index>
  5930  1798151335.206796 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/info/exclude", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/info/exclude>
  5930  1798151335.206863 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".gitignore", O_RDONLY|O_NOFOLLOW) = 4</tmp/g/gate-\303\251/.gitignore>
  5930  1798151335.206894 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/src>
  5930  1798151335.206926 openat(AT_FDCWD</tmp/g/gate-\303\251>, "kit/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/kit>
  5922  1798151335.227535 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5931  1798151335.228652 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "rev-parse", "--show-toplevel"], 0x557b6f8028d0 /* 48 vars */ <unfinished ...>
  5922  1798151335.229629 <... clone3 resumed>) = 5931
  5922  1798151335.229661 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/proc/self/oom_score_adj", O_WRONLY|O_CREAT|O_TRUNC, 0666 <unfinished ...>
  5931  1798151335.229675 <... execve resumed>) = 0
  5931  1798151335.230603 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5931  1798151335.230637 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5931  1798151335.230719 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5922  1798151335.254774 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5932  1798151335.259425 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "worktree", "list", "--porcelain"], 0x557b6f82ebf0 /* 48 vars */ <unfinished ...>
  5922  1798151335.263031 <... clone3 resumed>) = 5932
  5932  1798151335.263247 <... execve resumed>) = 0
  5932  1798151335.264989 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5932  1798151335.265050 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5932  1798151335.265110 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5932  1798151335.265158 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5932  1798151335.265204 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5932  1798151335.265232 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/refs/heads/main", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/refs/heads/main>
  5922  1798151335.275221 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5936  1798151335.284171 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "rev-parse", "--show-toplevel"], 0x557b6f82e5e0 /* 48 vars */ <unfinished ...>
  5922  1798151335.284266 <... clone3 resumed>) = 5936
  5922  1798151335.284292 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/proc/self/oom_score_adj", O_WRONLY|O_CREAT|O_TRUNC, 0666 <unfinished ...>
  5936  1798151335.284299 <... execve resumed>) = 0
  5936  1798151335.287486 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5936  1798151335.287543 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5936  1798151335.287745 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5922  1798151335.289225 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5937  1798151335.290973 execve("/usr/bin/env", ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "-u", "GIT_COMMON_DIR", "-u", "GIT_OBJECT_DIRECTORY", "git", "--no-replace-objects", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], 0x557b6f82ebf0 /* 48 vars */ <unfinished ...>
  5922  1798151335.291289 <... clone3 resumed>) = 5937
  5937  1798151335.291426 <... execve resumed>) = 0
  5937  1798151335.293166 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  5937  1798151335.293188 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5937  1798151335.293290 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5937  1798151335.293330 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  5937  1798151335.293351 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/index", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/index>
  5937  1798151335.293608 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/info/exclude", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/info/exclude>
  5937  1798151335.293659 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".gitignore", O_RDONLY|O_NOFOLLOW) = 4</tmp/g/gate-\303\251/.gitignore>
  5937  1798151335.293677 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/src>
  5937  1798151335.293752 openat(AT_FDCWD</tmp/g/gate-\303\251>, "kit/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/kit>
  5922  1798151335.303060 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/10317213526138-5922-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 7</tmp/g/gate-\303\251/.git/gate-run.line/10317213526138-5922-0>
  5922  1798151335.318242 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5938  1798151335.323068 execve("/usr/bin/python3", ["python3", "many.py"], 0x557b6f82ebf0 /* 48 vars */ <unfinished ...>
  5922  1798151335.323171 <... clone3 resumed>) = 5938
  5938  1798151335.323995 <... execve resumed>) = 0
  5938  1798151335.346094 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/many.py>
  5938  1798151335.346153 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY) = 3</tmp/g/gate-\303\251/many.py>
  5938  1798151335.355215 clone3({flags=CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|CLONE_SETTLS|CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID, child_tid=0x7f81fa3cc990, parent_tid=0x7f81fa3cc990, exit_signal=0, stack=0x7f81f9bcc000, stack_size=0x7fff40, tls=0x7f81fa3cc6c0} => {parent_tid=[5940]}, 88) = 5940
  5940  1798151335.355488 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f1", O_RDONLY|O_CLOEXEC <unfinished ...>
  5938  1798151335.355506 clone3({flags=CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|CLONE_SETTLS|CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID, child_tid=0x7f81f9bc7990, parent_tid=0x7f81f9bc7990, exit_signal=0, stack=0x7f81f93c7000, stack_size=0x7fff40, tls=0x7f81f9bc76c0} <unfinished ...>
  5940  1798151335.355538 <... openat resumed>) = 3</tmp/g/gate-\303\251/src/f1>
  5938  1798151335.355546 <... clone3 resumed> => {parent_tid=[5941]}, 88) = 5941
  5941  1798151335.355762 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f2", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/src/f2>
  5941  1798151335.355874 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".build/5938", O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC, 0666 <unfinished ...>
  5938  1798151335.355881 clone3({flags=CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|CLONE_SETTLS|CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID, child_tid=0x7f81f93c2990, parent_tid=0x7f81f93c2990, exit_signal=0, stack=0x7f81f8bc2000, stack_size=0x7fff40, tls=0x7f81f93c26c0} <unfinished ...>
  5938  1798151335.355920 <... clone3 resumed> => {parent_tid=[5942]}, 88) = 5942
  5940  1798151335.356290 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/python3.13/__pycache__/linecache.cpython-313.pyc", O_RDONLY|O_CLOEXEC <unfinished ...>
  5942  1798151335.356348 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f3", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/src/f3>
  5941  1798151335.358642 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/python3.13/threading.py", O_RDONLY|O_CLOEXEC <unfinished ...>
  5940  1798151335.358654 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/python3.13/threading.py", O_RDONLY|O_CLOEXEC <unfinished ...>
  5942  1798151335.358935 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY|O_CLOEXEC <unfinished ...>
  5941  1798151335.358945 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY|O_CLOEXEC <unfinished ...>
  5940  1798151335.359051 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY|O_CLOEXEC <unfinished ...>
  5941  1798151335.359062 <... openat resumed>) = 3</tmp/g/gate-\303\251/many.py>
  5941  1798151335.359222 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/python3.13/__pycache__/ast.cpython-313.pyc", O_RDONLY|O_CLOEXEC <unfinished ...>
  5942  1798151335.359238 <... openat resumed>) = 3</tmp/g/gate-\303\251/many.py>
  5940  1798151335.359248 <... openat resumed>) = 4</tmp/g/gate-\303\251/many.py>
  5938  1798151335.361427 clone3({flags=CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|CLONE_SETTLS|CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID, child_tid=0x7f81f93c2990, parent_tid=0x7f81f93c2990, exit_signal=0, stack=0x7f81f8bc2000, stack_size=0x7fff40, tls=0x7f81f93c26c0}, 88) = -1 EAGAIN (Resource temporarily unavailable)
  5938  1798151335.361639 vfork( <unfinished ...>
  5943  1798151335.362181 execve("/usr/bin/cat", ["cat", "src/f4"], 0x7ffddfd17d70 /* 48 vars */ <unfinished ...>
  5938  1798151335.362331 <... vfork resumed>) = 5943
  5943  1798151335.362539 <... execve resumed>) = 0
  5943  1798151335.362929 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f4", O_RDONLY) = 3</tmp/g/gate-\303\251/src/f4>
  5922  1798151335.418210 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/10317328675752-5922-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 6</tmp/g/gate-\303\251/.git/gate-run.line/10317328675752-5922-0>
  5922  1798151335.430367 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/10317340828894-5922-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 7</tmp/g/gate-\303\251/.git/gate-run.line/10317340828894-5922-0>
  5922  1798151335.442304 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7fd40e41d000, stack_size=0x9000}, 88 <unfinished ...>
  5944  1798151335.443782 execve("/usr/bin/sh", ["sh", "-c", "mkdir -p kit/.build/out/Debug && cp /usr/bin/true kit/.build/out/Debug/KitTests-test-runner && cat src/f1 & cat 'src/a \"b\"' & kit/.build/out/Debug/KitTests-test-runner; for n in 1 2 3 4 5 6; do cat src/f$n & $PWD/kit/.build/out/Debug/KitTests-test-runner --filter '^KitTests' & done; wait"], 0x557b6f810940 /* 48 vars */ <unfinished ...>
  5922  1798151335.444911 <... clone3 resumed>) = 5944
  5922  1798151335.444943 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/proc/self/oom_score_adj", O_WRONLY|O_CREAT|O_TRUNC, 0666 <unfinished ...>
  5944  1798151335.444963 <... execve resumed>) = 0
  5944  1798151335.446113 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7faaa76b3a10) = 5945
  5944  1798151335.446188 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7faaa76b3a10) = 5946
  5944  1798151335.446329 vfork( <unfinished ...>
  5945  1798151335.447679 vfork( <unfinished ...>
  5946  1798151335.447754 execve("/usr/bin/cat", ["cat", "src/a \"b\""], 0x55625c01a3a8 /* 48 vars */ <unfinished ...>
  5948  1798151335.448430 execve("/usr/bin/mkdir", ["mkdir", "-p", "kit/.build/out/Debug"], 0x55625c01a5b8 /* 48 vars */ <unfinished ...>
  5945  1798151335.448505 <... vfork resumed>) = 5948
  5948  1798151335.448729 <... execve resumed>) = 0
  5947  1798151335.448748 execve("kit/.build/out/Debug/KitTests-test-runner", ["kit/.build/out/Debug/KitTests-test-runner"], 0x55625c01a3b0 /* 48 vars */ <unfinished ...>
  5948  1798151335.448832 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5944  1798151335.448848 <... vfork resumed>) = 5947
  5947  1798151335.448857 <... execve resumed>) = 0
  5944  1798151335.449169 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5944  1798151335.449252 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5949
  5948  1798151335.449407 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/proc/filesystems", O_RDONLY|O_CLOEXEC <unfinished ...>
  5944  1798151335.449414 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5946  1798151335.449654 <... execve resumed>) = 0
  5946  1798151335.450437 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/locale/locale-archive", O_RDONLY|O_CLOEXEC <unfinished ...>
  5948  1798151335.450454 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/locale/locale-archive", O_RDONLY|O_CLOEXEC <unfinished ...>
  5946  1798151335.450689 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/a \"b\"", O_RDONLY <unfinished ...>
  5944  1798151335.450701 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5950
  5946  1798151335.450976 <... openat resumed>) = 3</tmp/g/gate-\303\251/src/a \"b\">
  5944  1798151335.451029 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5945  1798151335.451073 vfork( <unfinished ...>
  5944  1798151335.451112 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5951
  5944  1798151335.451141 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7faaa76b3a10) = 5952
  5950  1798151335.451221 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5944  1798151335.451267 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5950  1798151335.451345 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x55625c01a5d8 /* 48 vars */ <unfinished ...>
  5944  1798151335.451388 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5953
  5944  1798151335.451412 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7faaa76b3a10) = 5954
  5944  1798151335.451514 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5949  1798151335.451584 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5944  1798151335.451619 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5956
  5944  1798151335.451677 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5949  1798151335.451729 execve("/usr/bin/cat", ["cat", "src/f1"], 0x55625c01a608 /* 48 vars */ <unfinished ...>
  5950  1798151335.451797 <... execve resumed>) = 0
  5955  1798151335.451805 execve("/usr/bin/cp", ["cp", "/usr/bin/true", "kit/.build/out/Debug/KitTests-test-runner"], 0x55625c01a8f8 /* 48 vars */ <unfinished ...>
  5950  1798151335.451878 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5944  1798151335.451899 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5957
  5949  1798151335.451952 <... execve resumed>) = 0
  5945  1798151335.451957 <... vfork resumed>) = 5955
  5944  1798151335.451961 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5950  1798151335.452033 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5951  1798151335.452061 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5944  1798151335.452976 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5958
  5955  1798151335.453006 <... execve resumed>) = 0
  5949  1798151335.453021 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.453061 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5951  1798151335.453083 execve("/usr/bin/cat", ["cat", "src/f2"], 0x55625c01a758 /* 48 vars */ <unfinished ...>
  5949  1798151335.453103 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.453122 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libselinux.so.1", O_RDONLY|O_CLOEXEC <unfinished ...>
  5953  1798151335.453163 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5952  1798151335.453186 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5954  1798151335.453233 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5949  1798151335.453259 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/locale/locale-archive", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.453302 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libacl.so.1", O_RDONLY|O_CLOEXEC <unfinished ...>
  5954  1798151335.453308 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x55625c01a728 /* 48 vars */ <unfinished ...>
  5944  1798151335.453335 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5953  1798151335.453364 execve("/usr/bin/cat", ["cat", "src/f3"], 0x55625c01a758 /* 48 vars */ <unfinished ...>
  5952  1798151335.453370 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x55625c01a728 /* 48 vars */ <unfinished ...>
  5958  1798151335.453394 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5951  1798151335.453552 <... execve resumed>) = 0
  5952  1798151335.453562 <... execve resumed>) = 0
  5944  1798151335.453566 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5959
  5955  1798151335.453703 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5954  1798151335.453709 <... execve resumed>) = 0
  5953  1798151335.453712 <... execve resumed>) = 0
  5952  1798151335.453715 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5951  1798151335.453721 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5949  1798151335.453726 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f1", O_RDONLY <unfinished ...>
  5944  1798151335.453731 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5949  1798151335.454086 <... openat resumed>) = 3</tmp/g/gate-\303\251/src/f1>
  5954  1798151335.454157 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5953  1798151335.454166 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.454549 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libpcre2-8.so.0", O_RDONLY|O_CLOEXEC <unfinished ...>
  5952  1798151335.454571 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5953  1798151335.455878 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5951  1798151335.455892 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5944  1798151335.455900 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5960
  5958  1798151335.455916 execve("/usr/bin/cat", ["cat", "src/f5"], 0x55625c01a7f8 /* 48 vars */ <unfinished ...>
  5955  1798151335.455928 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/proc/filesystems", O_RDONLY|O_CLOEXEC <unfinished ...>
  5954  1798151335.455935 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5957  1798151335.455983 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5944  1798151335.455997 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD <unfinished ...>
  5959  1798151335.456029 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5957  1798151335.456036 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x55625c01a7c8 /* 48 vars */ <unfinished ...>
  5956  1798151335.456042 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5955  1798151335.456087 openat(AT_FDCWD</tmp/g/gate-\303\251>, "kit/.build/out/Debug/KitTests-test-runner", O_RDONLY|O_PATH|O_DIRECTORY <unfinished ...>
  5959  1798151335.456097 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x55625c01a7c8 /* 48 vars */ <unfinished ...>
  5953  1798151335.456111 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/locale/locale-archive", O_RDONLY|O_CLOEXEC <unfinished ...>
  5944  1798151335.456122 <... clone resumed>, child_tidptr=0x7faaa76b3a10) = 5961
  5956  1798151335.456146 execve("/usr/bin/cat", ["cat", "src/f4"], 0x55625c01a7f8 /* 48 vars */ <unfinished ...>
  5957  1798151335.456158 <... execve resumed>) = 0
  5955  1798151335.456186 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/bin/true", O_RDONLY <unfinished ...>
  5957  1798151335.456211 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5951  1798151335.456220 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/locale/locale-archive", O_RDONLY|O_CLOEXEC <unfinished ...>
  5958  1798151335.456232 <... execve resumed>) = 0
  5958  1798151335.456276 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5959  1798151335.456307 <... execve resumed>) = 0
  5957  1798151335.456319 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.456326 openat(AT_FDCWD</tmp/g/gate-\303\251>, "kit/.build/out/Debug/KitTests-test-runner", O_WRONLY|O_TRUNC <unfinished ...>
  5959  1798151335.457556 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5951  1798151335.457608 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f2", O_RDONLY <unfinished ...>
  5958  1798151335.457635 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5953  1798151335.457644 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f3", O_RDONLY <unfinished ...>
  5953  1798151335.457785 <... openat resumed>) = 3</tmp/g/gate-\303\251/src/f3>
  5958  1798151335.457804 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/locale/locale-archive", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.457812 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/locale.alias", O_RDONLY|O_CLOEXEC <unfinished ...>
  5960  1798151335.457823 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5951  1798151335.457834 <... openat resumed>) = 3</tmp/g/gate-\303\251/src/f2>
  5958  1798151335.458027 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/locale.alias", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.458035 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US.UTF-8/LC_MESSAGES/coreutils.mo", O_RDONLY <unfinished ...>
  5958  1798151335.458079 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US.UTF-8/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5955  1798151335.458086 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US.utf8/LC_MESSAGES/coreutils.mo", O_RDONLY <unfinished ...>
  5958  1798151335.458110 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US.utf8/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5955  1798151335.458115 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US/LC_MESSAGES/coreutils.mo", O_RDONLY <unfinished ...>
  5958  1798151335.458140 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5955  1798151335.458145 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en.UTF-8/LC_MESSAGES/coreutils.mo", O_RDONLY <unfinished ...>
  5958  1798151335.458171 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en.UTF-8/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5955  1798151335.458181 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en.utf8/LC_MESSAGES/coreutils.mo", O_RDONLY <unfinished ...>
  5958  1798151335.458205 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en.utf8/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5955  1798151335.458214 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en/LC_MESSAGES/coreutils.mo", O_RDONLY <unfinished ...>
  5958  1798151335.458270 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5955  1798151335.458284 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US.UTF-8/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5959  1798151335.458327 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.458413 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US.utf8/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5960  1798151335.461567 execve("/usr/bin/cat", ["cat", "src/f6"], 0x55625c01a898 /* 48 vars */ <unfinished ...>
  5956  1798151335.461608 <... execve resumed>) = 0
  5955  1798151335.461615 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en_US/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5956  1798151335.461753 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5961  1798151335.461879 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/dev/null", O_RDONLY <unfinished ...>
  5956  1798151335.461890 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.465660 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en.UTF-8/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5960  1798151335.465869 <... execve resumed>) = 0
  5956  1798151335.465911 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/lib/locale/locale-archive", O_RDONLY|O_CLOEXEC <unfinished ...>
  5955  1798151335.465921 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en.utf8/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5961  1798151335.465929 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x55625c01a868 /* 48 vars */ <unfinished ...>
  5960  1798151335.465958 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5956  1798151335.465995 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f4", O_RDONLY <unfinished ...>
  5955  1798151335.466002 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/usr/share/locale/en/LC_MESSAGES/libc.mo", O_RDONLY <unfinished ...>
  5956  1798151335.466010 <... openat resumed>) = 3</tmp/g/gate-\303\251/src/f4>
  5961  1798151335.466195 <... execve resumed>) = 0
  5960  1798151335.466207 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f6", O_RDONLY <unfinished ...>
  5961  1798151335.466245 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC <unfinished ...>
  5922  1798151335.482649 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/10317391853470-5922-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 6</tmp/g/gate-\303\251/.git/gate-run.line/10317391853470-5922-0>
  """#
