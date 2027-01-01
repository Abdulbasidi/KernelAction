# ruby 6.18 follow-up fixes

The HyperOS 4 test reaches Android, then crashes in the RT scheduler. Two
captured pstore records show `enqueue_task_rt` warning at `rt.c:1189` from
the first `sched_change` destructor in `rt_mutex_setprio`, followed by
`BUG_ON(!rt_task(push_task))` at `rt.c:2021`.

The MediaTek Task Turbo prelude overwrote a fair-policy task's effective
priority while it could still have an inherited RT priority and belong to
`rt_sched_class`. The first guard then re-enqueued it through the RT class
with a fair priority. `task-turbo-pi.patch` changes only the normal-priority
baseline there. The existing main path updates effective priority and
scheduler class together, with the appropriate dequeue/enqueue flags.

Keep the earlier reserved-DRAM mapping fix for `log_store`. Keep SukiSU,
the paired source-built device trees, and SELinux permissive. Set the
release string to `6.18.33-android16-gd40c72d8a311` at the user's request.
The base version and commit hash identify the actual pinned source;
`android16` is a requested display label. Suppress the SCM plus sign and
check the generated release after compilation and the final Image banner.

Compilation and artifact checks do not replace runtime testing on ruby.
Phone logs and the user's HyperOS ramdisk are kept outside this repository.
