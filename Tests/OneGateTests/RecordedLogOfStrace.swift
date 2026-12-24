/// What `one-gate reads` kept of strace's log of the gate that `theRecordedLogTellsWhatEachStepOpened` tells of, in the
/// repository /tmp/g/gate-é.
let recordedLogOfStrace = #"""
  122162 1798152273.088414 execve("/tmp/g/bin/one-gate", ["/tmp/g/bin/one-gate", "test", "--all", "--steps-to=/tmp/g/stepsn"], 0x7ffd74aabd40 /* 46 vars */) = 0
  122162 1798152273.099560 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122165
  122165 1798152273.104689 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122165 1798152273.104718 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122165 1798152273.104773 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122162 1798152273.107478 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/one-gate.json", O_RDONLY|O_NONBLOCK) = 5</tmp/g/gate-\303\251/one-gate.json>
  122162 1798152273.111158 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122166
  122166 1798152273.116599 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122166 1798152273.116636 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122166 1798152273.116714 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122162 1798152273.119732 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122167
  122167 1798152273.127693 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122167 1798152273.127727 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122167 1798152273.127804 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122167 1798152273.127867 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122167 1798152273.127902 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/index", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/index>
  122167 1798152273.127973 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/info/exclude", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/info/exclude>
  122167 1798152273.128060 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".gitignore", O_RDONLY|O_NOFOLLOW) = 4</tmp/g/gate-\303\251/.gitignore>
  122167 1798152273.128094 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/src>
  122167 1798152273.128133 openat(AT_FDCWD</tmp/g/gate-\303\251>, "kit/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/kit>
  122168 1798152273.142313 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122168 1798152273.142337 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122168 1798152273.142389 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122162 1798152273.137590 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122168
  122162 1798152273.146331 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.lock", O_RDWR|O_CREAT|O_CLOEXEC, 0644) = 5</tmp/g/gate-\303\251/.git/gate-run.lock>
  122162 1798152273.146386 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/11255056851923-122162-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 6</tmp/g/gate-\303\251/.git/gate-run.line/11255056851923-122162-0>
  122162 1798152273.146477 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 7</tmp/g/gate-\303\251/.git/gate-run.line>
  122162 1798152273.146534 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.holder", O_RDONLY|O_CLOEXEC) = 7</tmp/g/gate-\303\251/.git/gate-run.holder>
  122162 1798152273.147293 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.try.lock", O_RDWR|O_CREAT|O_CLOEXEC, 0644) = 7</tmp/g/gate-\303\251/.git/gate-run.try.lock>
  122162 1798152273.147366 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.try.line/11255057832370-122162-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 8</tmp/g/gate-\303\251/.git/gate-run.try.line/11255057832370-122162-0>
  122162 1798152273.147419 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.try.line", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 9</tmp/g/gate-\303\251/.git/gate-run.try.line>
  122162 1798152273.148053 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/11255058509633-122162-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 7</tmp/g/gate-\303\251/.git/gate-run.line/11255058509633-122162-0>
  122162 1798152273.148810 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/11255059127308-122162-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 6</tmp/g/gate-\303\251/.git/gate-run.line/11255059127308-122162-0>
  122162 1798152273.149310 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/one-gate.json", O_RDONLY|O_NONBLOCK) = 7</tmp/g/gate-\303\251/one-gate.json>
  122162 1798152273.150164 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122169
  122169 1798152273.154724 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122169 1798152273.154763 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122169 1798152273.154881 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122162 1798152273.160567 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122170
  122170 1798152273.162647 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122170 1798152273.162685 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122170 1798152273.162761 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122170 1798152273.162843 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122170 1798152273.162877 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/index", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/index>
  122170 1798152273.162942 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/info/exclude", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/info/exclude>
  122170 1798152273.163028 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".gitignore", O_RDONLY|O_NOFOLLOW) = 4</tmp/g/gate-\303\251/.gitignore>
  122170 1798152273.163063 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/src>
  122170 1798152273.163108 openat(AT_FDCWD</tmp/g/gate-\303\251>, "kit/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/kit>
  122162 1798152273.168973 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122171
  122171 1798152273.171518 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122171 1798152273.171587 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122171 1798152273.171672 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122162 1798152273.174239 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122172
  122172 1798152273.176396 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122172 1798152273.176427 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122172 1798152273.176496 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122172 1798152273.176548 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122172 1798152273.176593 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122172 1798152273.176617 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/refs/heads/main", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/refs/heads/main>
  122162 1798152273.180101 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122173
  122173 1798152273.182154 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122173 1798152273.182238 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122173 1798152273.182347 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122162 1798152273.186027 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122174
  122174 1798152273.188210 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/HEAD", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/HEAD>
  122174 1798152273.188241 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122174 1798152273.188314 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122174 1798152273.188367 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/config", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/config>
  122174 1798152273.188395 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/index", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/index>
  122174 1798152273.188455 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".git/info/exclude", O_RDONLY) = 3</tmp/g/gate-\303\251/.git/info/exclude>
  122174 1798152273.188513 openat(AT_FDCWD</tmp/g/gate-\303\251>, ".gitignore", O_RDONLY|O_NOFOLLOW) = 4</tmp/g/gate-\303\251/.gitignore>
  122174 1798152273.188536 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/src>
  122174 1798152273.188562 openat(AT_FDCWD</tmp/g/gate-\303\251>, "kit/", O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_DIRECTORY) = 4</tmp/g/gate-\303\251/kit>
  122162 1798152273.191867 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/11255102330609-122162-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 7</tmp/g/gate-\303\251/.git/gate-run.line/11255102330609-122162-0>
  122162 1798152273.193293 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122175
  122175 1798152273.202360 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/many.py>
  122175 1798152273.202436 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY) = 3</tmp/g/gate-\303\251/many.py>
  122175 1798152273.211964 clone3({flags=CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|CLONE_SETTLS|CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID, child_tid=0x7fda8c6ff990, parent_tid=0x7fda8c6ff990, exit_signal=0, stack=0x7fda8beff000, stack_size=0x7fff40, tls=0x7fda8c6ff6c0} => {parent_tid=[122176]}, 88) = 122176
  122176 1798152273.212264 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f1", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/src/f1>
  122175 1798152273.212295 clone3({flags=CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|CLONE_SETTLS|CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID, child_tid=0x7fda8befe990, parent_tid=0x7fda8befe990, exit_signal=0, stack=0x7fda8b6fe000, stack_size=0x7fff40, tls=0x7fda8befe6c0} => {parent_tid=[122177]}, 88) = 122177
  122177 1798152273.212514 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f2", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/src/f2>
  122175 1798152273.212562 clone3({flags=CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|CLONE_SETTLS|CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID, child_tid=0x7fda8b6fd990, parent_tid=0x7fda8b6fd990, exit_signal=0, stack=0x7fda8aefd000, stack_size=0x7fff40, tls=0x7fda8b6fd6c0} => {parent_tid=[122178]}, 88) = 122178
  122178 1798152273.212829 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f3", O_RDONLY|O_CLOEXEC) = 4</tmp/g/gate-\303\251/src/f3>
  122176 1798152273.216658 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/many.py>
  122177 1798152273.216736 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/many.py>
  122178 1798152273.216998 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/many.py", O_RDONLY|O_CLOEXEC) = 3</tmp/g/gate-\303\251/many.py>
  122175 1798152273.219984 vfork()        = 122179
  122179 1798152273.221080 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f4", O_RDONLY) = 3</tmp/g/gate-\303\251/src/f4>
  122162 1798152273.247723 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/11255157669886-122162-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 6</tmp/g/gate-\303\251/.git/gate-run.line/11255157669886-122162-0>
  122162 1798152273.249129 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/11255159594414-122162-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 7</tmp/g/gate-\303\251/.git/gate-run.line/11255159594414-122162-0>
  122162 1798152273.250715 clone3({flags=CLONE_VM|CLONE_VFORK|CLONE_CLEAR_SIGHAND, exit_signal=SIGCHLD, stack=0x7f9af14a3000, stack_size=0x9000}, 88) = 122180
  122180 1798152273.252465 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122181
  122180 1798152273.252545 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122182
  122180 1798152273.252660 vfork()        = 122183
  122183 1798152273.252725 execve("kit/.build/out/Debug/KitTests-test-runner", ["kit/.build/out/Debug/KitTests-test-runner"], 0x5645c81313b0 /* 48 vars */) = 0
  122181 1798152273.252808 vfork()        = 122184
  122182 1798152273.253498 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/a \"b\"", O_RDONLY) = 3</tmp/g/gate-\303\251/src/a \"b\">
  122180 1798152273.253451 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122185
  122185 1798152273.258866 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f1", O_RDONLY) = 3</tmp/g/gate-\303\251/src/f1>
  122180 1798152273.260253 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122186
  122180 1798152273.260392 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122187
  122180 1798152273.260485 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122188
  122180 1798152273.260727 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122190
  122181 1798152273.260602 vfork()        = 122189
  122189 1798152273.260731 execve("/usr/bin/cp", ["cp", "/usr/bin/true", "kit/.build/out/Debug/KitTests-test-runner"], 0x5645c81318f8 /* 48 vars */) = 0
  122180 1798152273.261032 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122191
  122188 1798152273.261024 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x5645c8131728 /* 48 vars */) = 0
  122180 1798152273.261183 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122192
  122180 1798152273.261343 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122193
  122187 1798152273.261578 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f2", O_RDONLY) = 3</tmp/g/gate-\303\251/src/f2>
  122180 1798152273.261523 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122194
  122191 1798152273.261536 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x5645c8131728 /* 48 vars */) = 0
  122190 1798152273.261783 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f3", O_RDONLY) = 3</tmp/g/gate-\303\251/src/f3>
  122193 1798152273.261796 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x5645c81317c8 /* 48 vars */) = 0
  122180 1798152273.261774 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122195
  122186 1798152273.262136 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x5645c81315d8 /* 48 vars */) = 0
  122180 1798152273.262344 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122196
  122192 1798152273.262553 openat(AT_FDCWD</tmp/g/gate-\303\251>, "src/f4", O_RDONLY) = 3</tmp/g/gate-\303\251/src/f4>
  122180 1798152273.262564 clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7f3c644f1a10) = 122197
  122195 1798152273.262718 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x5645c81317c8 /* 48 vars */) = 0
  122197 1798152273.262923 execve("/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", ["/tmp/g/gate-\303\251/kit/.build/out/Debug/KitTests-test-runner", "--filter", "^KitTests"], 0x5645c8131868 /* 48 vars */) = 0
  122162 1798152273.271722 openat(AT_FDCWD</tmp/g/gate-\303\251>, "/tmp/g/gate-\303\251/.git/gate-run.line/11255180502922-122162-0", O_RDWR|O_CREAT|O_EXCL|O_CLOEXEC, 0644) = 6</tmp/g/gate-\303\251/.git/gate-run.line/11255180502922-122162-0>
  """#
