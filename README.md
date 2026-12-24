# CalculiX with MUMPS in Docker

A Docker image with CalculiX CrunchiX 2.24 from
[CalculiX-CrunchiX-MultiSolver](https://github.com/carlomontec/CalculiX-CrunchiX-MultiSolver),
with the solvers MUMPS (default) and SPOOLES, and
[abq2ccx](https://github.com/sandervdbroek/abq2ccx) to convert Abaqus decks.
`ccx-submit` runs a job in the background and emails you when it ends.

## 1. Build the image

```bash
docker build -t ccx-mumps .
```

The first build compiles CalculiX and takes several minutes. The image runs on
the type of machine that built it (ARM64 on an Apple Silicon Mac). For an x86_64
Linux machine or cluster, see section 7.

## 2. Submit a job

Try the example, without email. It ends with "cantilever finished", and
`examples/cantilever.dat` shows a tip deflection of -2.98 mm.

```bash
./ccx-submit --no-email --wait examples/cantilever.inp
```

Run your own job in the background with 6 threads and get an email at the end:

```bash
./ccx-submit -n 6 ~/models/bracket.inp
```

You can close the terminal after submitting. The results (`.frd`, `.dat`, `.sta`)
and the full solver output (`bracket.ccx.log`) are written next to the deck.

| Task | Command |
|:--|:--|
| Follow a job | `tail -f ~/models/bracket.ccx.log` |
| List running jobs | `docker ps --filter label=ccx-submit` |
| Stop a job | `docker stop <name>` (the name is printed at submission) |
| Limit memory | `./ccx-submit -m 12g job.inp` |
| Run several decks, one after another | `./ccx-submit -n 6 a.inp b.inp c.inp` |
| Run up to 3 decks at the same time | `./ccx-submit -n 2 -j 3 a.inp b.inp c.inp` |
| Also make a page with the results in 3D | `./ccx-submit --viewer ccxview.html job.inp` |
| Also convert the results for ParaView | `./ccx-submit -p job.inp` |
| Send to someone else | `./ccx-submit -t colleague@example.com job.inp` |
| Get one email when all decks have ended | `./ccx-submit --one-email a.inp b.inp c.inp` |
| All options | `./ccx-submit --help` |

Several decks each send an email when they end. With `--one-email` you get one email when
all have ended. That needs Linux with Python: on a Mac, each deck sends its own. Decks that
write restart files with `*RESTART, WRITE, OVERLAY` can only run at the same time if
each has its own folder, because CalculiX uses the same file name for all of them.

With `--viewer`, each job also gets `job.html`: one file with the results and a viewer, which
opens in a browser without installing anything. The email links to it. The viewer is
[ccxview](https://github.com/BasemRajjoub/ccxview), which is not part of this repository.
Download `ccxview-web.zip` from its
[releases](https://github.com/BasemRajjoub/ccxview/releases) and unpack `ccxview.html`. Read its
license first: it is free for personal use, small companies and non-commercial research, and
others need a paid license. Results of more than 1 GB are too large for such a page. For older
results: `python3 docker/frd2html ccxview.html job.frd`.

With `-p`, open `job.pvd` in [ParaView](https://www.paraview.org) and keep the folder
`job_paraview` next to it. Results have the names you know from Abaqus, such as `U`, `S` and
`PEEQ`, and the von Mises and principal stresses are added. You can also convert older results:
`python3 docker/frd2paraview job.frd` needs only Python 3.6 or newer.

## 3. Set up email

```bash
mkdir -p ~/.config/ccx-submit
```

```bash
cp smtp.env.example ~/.config/ccx-submit/smtp.env
```

```bash
chmod 600 ~/.config/ccx-submit/smtp.env
```

Fill in the file with your mail server's details, then send a test message:

```bash
./ccx-submit --test-email
```

It shows the settings file and server it uses and, if sending fails, the reason. If
your mail server needs no login, leave `SMTP_USER` and `SMTP_PASSWORD` empty.

The password is stored as plain text, so use an app password if your provider
offers them. Gmail requires one: host `smtp.gmail.com`, port `587`, `starttls`.

On Linux, the email is sent by the machine itself, because a container cannot always
reach the mail server. This needs Python 3.6 or newer and the whole repository, not
just the `ccx-submit` file. Otherwise, and on a Mac, the container sends it.

The email says whether the job finished, failed or was stopped, and includes the
run time, peak memory, error messages, output files and the last lines of the log.

## 4. Convert an Abaqus deck

```bash
./ccx-submit --convert ~/models/bracket.inp
```

This writes `bracket_ccx.inp` and a report, `bracket_ccx.log`. Read the warnings
in the report before you trust the model, then submit the converted deck:

```bash
./ccx-submit -n 6 ~/models/bracket_ccx.inp
```

If CalculiX lacks something the deck needs, the converter leaves it out and says so. With
`--convert --approximate` it writes the closest equivalent instead, such as a plain static step
for a Riks step. Each replacement is marked `[APPROX]` and gives a simpler model than yours.

`abq2ccx` has more options, described in its
[user guide](https://github.com/sandervdbroek/abq2ccx/blob/main/docs/user-guide.md). To use
them, run it as in section 5, with `abq2ccx bracket.inp` instead of `ccx bracket`.

## 5. Run without the script

```bash
cd ~/models
```

```bash
docker run --rm -it --user "$(id -u):$(id -g)" -e OMP_NUM_THREADS=6 -v "$PWD":/work ccx-mumps ccx bracket
```

Give the job name without `.inp`. `OMP_NUM_THREADS` sets the number of CPU threads.

## 6. Good to know

- **Solver.** MUMPS is used unless the deck says otherwise. If you have problems with
  it, choose another solver in each step of the deck, such as `*STATIC, SOLVER=SPOOLES`:
  - `SPOOLES` is the classic CalculiX solver. It gives the same results but is slower,
    because it uses one thread for the equations.
  - `ITERATIVE SCALING` needs much less memory and gives nearly the same results. It can crash
    on contact with friction. Frequency and buckling steps use MUMPS anyway.
  - Do not use `ITERATIVE CHOLESKY`: it stops early. On a solid block with a point load,
    its displacements were 2 to 4 % off.

  Decks exported from other tools often contain `SOLVER=PARDISO` or `PASTIX`, which are
  not in this image. `ccx-submit` refuses these.
- **Included files** (`*INCLUDE`) must be in the deck's folder or below it. The
  container cannot see anything else.
- **Deck names** cannot contain spaces. Folder names can.
- **Memory.** MUMPS keeps the whole factorization in memory. A solid block with
  86,000 equations needed 1.1 GB; one with 200,000 ran out with 2.7 GB free. On a
  Mac, Docker only gets the memory of its virtual machine. With Colima, change it
  as below; this stops all running containers.

  ```bash
  colima stop
  ```

  ```bash
  colima start --cpu 8 --memory 24
  ```

- **When no email is sent.** Restarting the computer kills the job without an
  email. On a Mac, so does restarting Docker. If the mail server cannot be
  reached, delivery is tried 5 times over about 8 minutes; the reason for a
  failure is at the end of `JOB.ccx.log`.
- **Sleep.** A sleeping laptop pauses the job. On a Mac, `caffeinate -s` in a
  second terminal prevents this while the power adapter is connected.
- **CalculiX version.** The image uses release `v2.24-multisolver-0.2`. To build
  another tag or branch, add `--build-arg CCX_REF=<tag>` to the build command.
- **abq2ccx version.** The image uses release 1.8.1. To build another release,
  add `--build-arg ABQ2CCX_VERSION=<version>`; CalculiX is not recompiled.

## 7. Run on a Linux cluster

Each [release](https://github.com/sandervdbroek/ccxdocker/releases) has ready-made
images for x86_64 Linux. Downloading them needs no login.

### With Apptainer or Singularity (most clusters)

Download the image once, on the cluster:

```bash
wget -O ~/ccx-mumps.sif https://github.com/sandervdbroek/ccxdocker/releases/latest/download/ccx-mumps-amd64.sif
```

Check it. With Singularity, type `singularity` instead of `apptainer`, here and below.

```bash
apptainer exec ~/ccx-mumps.sif abq2ccx --version
```

Then submit jobs through the cluster's scheduler. For Slurm, save this as
`bracket.sh` in the deck's folder and run `sbatch bracket.sh`:

```bash
#!/bin/bash
#SBATCH --job-name=bracket
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=12:00:00
#SBATCH --mail-type=END,FAIL
#SBATCH --mail-user=me@example.com

export OMP_NUM_THREADS=$SLURM_CPUS_PER_TASK
apptainer exec --bind "$PWD" ~/ccx-mumps.sif ccx-job run bracket
```

Use one node and one task: this CalculiX runs on many cores but not across nodes.

Here Slurm sends the email. To get the more detailed email from section 3
instead, remove the two `mail` lines, put `smtp.env` on the cluster and add the
line below before `apptainer`. This only works if the compute nodes can reach
your mail server.

```bash
export SMTP_CONFIG=$HOME/.config/ccx-submit/smtp.env
```

### With Docker

Your user needs permission to run `docker`. Load the image on every node that
will run jobs, because Docker stores images per machine:

```bash
wget https://github.com/sandervdbroek/ccxdocker/releases/latest/download/ccx-mumps-amd64.tar.gz
```

```bash
docker load -i ccx-mumps-amd64.tar.gz
```

```bash
docker tag ccx-mumps:amd64 ccx-mumps
```

Get the submit script and run the example:

```bash
git clone https://github.com/sandervdbroek/ccxdocker.git ~/ccxdocker
```

```bash
~/ccxdocker/ccx-submit --no-email --wait ~/ccxdocker/examples/cantilever.inp
```

Set up email as in section 3, then submit jobs as in section 2. On a shared
machine, always set the threads and memory: by default a job uses every CPU and
has no memory limit.

```bash
~/ccxdocker/ccx-submit -n 16 -m 60g ~/models/bracket.inp
```

If the cluster uses Slurm, save this as `bracket.sh` in the deck's folder and run
`sbatch bracket.sh`. Without `--wait`, Slurm would end the job as soon as it starts.

```bash
#!/bin/bash
#SBATCH --job-name=bracket
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=12:00:00

~/ccxdocker/ccx-submit --wait -n "$SLURM_CPUS_PER_TASK" -m 60g bracket.inp
```

- **Limits.** Slurm's CPU and memory limits usually do not apply to Docker
  containers. Keep `-n` and `-m` within what the job requests.
- **Cancelling.** After `scancel`, or when the time limit is reached, the container
  may keep running. Find it with `docker ps --filter label=ccx-submit` and stop it
  with `docker stop <name>`.
- **Rootless Docker.** `ccx-submit` detects it. Three things are different:
  - Docker, and any running job, stops when you log out, unless you run
    `loginctl enable-linger` once. Some clusters only let an administrator do this.
  - The memory limit `-m` does not work on every system. `ccx-submit` warns you if
    it has no effect.
  - In the `docker run` command of section 5, use `--user 0:0` instead of
    `--user "$(id -u):$(id -g)"`.
- **Shared folders.** Run jobs from a folder you own. Docker cannot write to a folder
  that you can only use as a member of a group.
- **Network drives.** If Docker cannot open the deck's folder, it may not be allowed
  to read your home folder over the network. Run from a local scratch disk instead.
- **Disk space.** With the options below, `ccx-submit` loads the image when it is
  needed and removes it after your last job:

  ```bash
  ~/ccxdocker/ccx-submit --image-file ~/ccx-mumps-amd64.tar.gz --unload -n 16 ~/models/bracket.inp
  ```

### Make a new release

GitHub builds and tests the image on every push to `main`. Pushing a tag also
publishes it as a release:

```bash
git tag v1.1 && git push origin v1.1
```

## License

The files in this repository are under the [MIT license](LICENSE). The software in
the image keeps its own licenses: CalculiX is GPL-2.0, MUMPS is CeCILL-C and
abq2ccx is MIT. Each release includes the CalculiX source it was built from.
