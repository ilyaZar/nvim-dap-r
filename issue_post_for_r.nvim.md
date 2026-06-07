Hi all,

thanks all for the contributions. I follow the project for quite a while but 
never dared to contribute. However, reading some of the discussions was very 
pleasant and interesting , I learned a lot !

I **think** I have a local rarr-backed DAP path working with nvim-dap. The
split is: rarr (see below) owns the live R session and DAP server,
rarr.nvim exposes session metadata, and nvim-dap-r only registers the Neovim
adapter/configs.

Today this is rarr-only. I would like to make nvim-dap-r less uncoupled, but a
normal R console would still need some DAP-capable backend; I have not decided
on the architecture about how to make plain R satisfy nvim-dap/nvim-dap-r by itself.

So, for the moment I ended up with a different approach, and follow an
architecture that is similar in to Positron's R/ark setup, though much smaller
in scope.

My understanding is that Positron is built on the vscode side, forked, while
the R runtime is provided by ark as a separate backend process. Ark exposes
services such as the jupyter kernel, LSP, and DAP, and Positron connects to
those services from the IDE layer.

That separation seems like the important architectural idea to me. The editor
UI, the language runtime, and the debugging/language services communicate over
some protocol instead of all living inside a coupled application process;
before RStudio crashed whenever R crashed and all this, my understanding is that
they wanted to get rid of this and came up with positron. I do not know
whether performance was a primary reason for that design, sometimes vscode
(forks) can be laggy, so it may make sense to delegate some work over to the
attached console. It also gives them a cleaner way to isolate the IDE from
the R session, which also fits the broader Positron model for supporting
more languages with trending python in data science and so on.

For rarr/nvim-dap-r, I am taking that separation, with the idea, that rarr owns
the live R process and DAP state, while neovim stays mostly on the client/UI
side through rarr.nvim , nvim-dap/nvim-dap-r.

rarr is needed to make the integration with a console seemless inside nvim.
I prefer insert/normal mode in both, the R-file buffers and the console whenever
and switch fast whenever I want, and also code sending didnt feel as nice from
the R file buffer side to the other two consoles; so I decided to implement a
console that works inside nvim and plays nicely with R.nvim. Ark and arf just
dont work nicely inside nvim, but I borrowed quite a bit from them. I believe
that nvim should have its own console for a better integration with inser/normal
mode, or use the standard console.

In additon, and tbh, I do not ont believe at all that any of the ports of ark
over to nvim , specifically R.nvim make sense. I dont see a reason for nvimcom
to be replaced by a jupyter kernel toolchain either; whats the point. So this
relates to https://github.com/R-nvim/R.nvim/issues/363.

But tat said, I do agree with the broader Positron/Ark architectural idea that the
editor side and the R runtime side benefit from being cleanly separated, and that
the R side can own a bit more.

Also, if the console/runtime layer and the neovim integration are developed together,
one can iterate on debugger behavior, metadata, package workflows and all that
without waiting for an unrelated upstream Posit team to expose exactly the
hooks one may want to have.

So my current bias is that the r/neovim community can own useful tooling around
R.nvim directly. I'll unlikely want to wait for ark to be useful in nvim, they
are going into another direction clearly. Instead, I want to borrow the
architectural things that make sense, keep the R.nvim integration compatible,
and implement the missing pieces in the rarr/rarr.nvim/nvim-dap-r stack.

### Roadmap

I think I prioritze like this:

- make nvim-dap-r independent from rarr/rarr.nvim (because thats just my preferred
way and people may not like it) and make it work for the standard R console

- add support for C++/Rcpp debugging, first in rarr and rarr.nvim, because thats
kind of what I need right now; I also would not expect an R-level DAP
server by itself to solve the whole problem; my guess is that a good neovim
workflow will need to coordinate R package/session context from the R side with
existing native debug adapters such as CodeLLDB or cppdbg.


I know this is lengthy non-issue , but still, if you find time, I will be
happy for any feedback !


### context

Now here is the thing , atm `nvim-dap-r` is intertwined with my rarr rust console
and the rarr.nvim plugins I use, but I dont want it to be that way in the future.
Hence a bit of context regarding this.

`rarr` is my rust based R console kind of a port from ark: it should be first
class for nvim users, a minimal version for nvim user community without the bloat.
Rarr is also influenced by arf, another project trying to improve on the standard
console since radian stopped being actively developed. My first approach was to
simply use this, but then I had a bad time using it inside nvim, sending code
over, and the nvim insert/normal mode along with the arf insert /normal mode just
doenst work well; it wasnt a nice user experience. Hence I did my own thing and
my own glue with rarr, rarr.nvim to make this work nicely: when I port, I try
to port only the relevant features, then refine to make them work inside nvim, I
dont want to have a bloated console offering features no one uses.

What I will add though is C++ and Rcpp debugging support, which both dont have;
I need this for my C++ work, and I want to stay in neovim but have the same
debugging experience and feeling when debugging C++ and Rcpp as if I were in
vscode. Thats a must.

So this is the current landscape: I started a bit of my own glue and tooling in 
rarr.nvim, mostly to customize R.nvim seperately, and out of that grew quiet a
lot of side projects. So far, it works nicely for me, I can use a debugger in
similar style as I do with nvim-dap-python when I work my python stuff.

### General architecture of rarr

I opted for an architecture similar to what the Posit+Positron team does: they
use a vscode fork, and an R console with jupyter kernel around. I assume they
need the jupyter kernel because thats a good way to desigg an API between the
vscode/positron-fork layer and the R console. I also assume thats due to 
some more subtle performance things, since vscode is a bit laggy sometimes
they want to have a couple of things such as the LSP and debugger to live in
the attached ark terminal, rather than the vscode UI, to make it appear less 
laggy. But thats more of a gut feeling for why I think they chose this path. It
also fits well with their recent effort for python integration and so on. That
choice seems to be driven by the crashing RStudio as well, which always crashes
when the R session itself crashes. I think they put quiet a lot of thought into
their architecture design and cleanly seperate those; its a bit visible on
their doc-pages if you read through it, them being happy that they eventually
detached the R session from the RStudio IDE and so on..

I decided to follow that path but when you have comments about the architecture
let me know.

I believe such architecture decisions will become more important in the future,
so one may want to catch mistakes or unwise decisions early on.

My current approach: for example, the LSP and debugger parts live in the rust 
rarr console, the nvim side is kept lightweight. That has implications for 
nvim-dap-r being lightweight in similar style to nvim-dap-python; however, the
fussenegger toolchain requires also `debugpy` for XXX. Which is not needed on
my side atm because it lives in the rust rarr console. But if I am going to make
nvim-dap-r more broadly available to other user toolings and nvim setups, that
will change.

### What I would like to do for the debugging stuff

I understand that nvim tooling in general is highly customized to every users 
needs. 

I would be very happy:

- if any of you could tell me more about the R setup being used
- other nvim plugins you find helpful when working with R

I want `nvim-dap-r` to work with the standard R console as well. I also want
to work around possible clashes with my rarr.nvim suite when other people use
other nvim plugins for R.

### What I would like to do more generally

Tbh I dont believe that any of the ports of ark over to nvim , specifically R.nvim
make sense. I dont see a reason for nvimcom to be replaced by a jupyter kernel 
toolchain. However, I agree with the positron architecture decision that some
things seem to work better in terms of moving toward a more IDE feeling when 
seperation takes place: in particular IDE side and the R console side. 

I agree with those folks that owning both, the console and IDE makes development
easier and you dont have to sit around and wait when upstream bug fixes occur.

Also I believe that it is quite possible for the R nvim user community to simply
own the tooling here around R.nvim. Personally, I dont need ark/ or wait for 
them to move out of beta or whatever. Its fully functional to my understanding,
I'll just port what I need, and add my stuff on top. I also dont believe they
will try to add C++ / Rcpp debugging behavior in the future, they will likely
rely on the vscode packages and tooling hoping those extensions will work in
positron, being a vscode fork, somehow too. 









I started a bit of my own glue and tooling in rarr.nvim, mostly to customize 
R.nvim seperately, and out of that grew quiet a lot of side projects:

1. rarr: rust based R console kind of a mix of ark and arf: it should be first
class for nvim users, a minimal version for nvim user community without the bloat
of the other implementations and things people usually wont need.
2. rarr.nvim: my personal glue for wokflow, and related things
3. nvim-dap-r: DAP implementation working with nvim-dap and in style
similar to nvim-dap-python
4. Rgolem.nvim: a helper plugin giving basically a buffer for quick creation of
throw away and testing shiny Apps in R; I do a lot of work for the {golem} pkg
because I need it for shiny App development so I needed some tooling here as well