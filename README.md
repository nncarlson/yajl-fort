YAJL-Fort: A Modern Fortran Interface to YAJL
=============================================

> [!IMPORTANT]
> **Migrate to fYAJL to remove the YAJL C library dependency**
>
> fYAJL 1.0 is a pure Fortran drop-in source replacement for the
> `yajl_fort` parser interface in YAJL-Fort 1.4. Rebuild your application
> against fYAJL to remove the YAJL dependency.
>
> Applications that use `fyajl_emitter` or the separate `json` module can
> continue to use YAJL-Fort.
>
> [fYAJL 1.0 release](https://github.com/nncarlson/fyajl/releases/tag/v1.0) ·
> [Installation guide](https://fyajl.readthedocs.io/en/v1.0/build.html)

The YAJL-Fort package provides a modern object-oriented Fortran interface to
the [YAJL](https://github.com/lloyd/yajl/) C library, which is an event-driven
parser for JSON data streams. [JSON](http://www.json.org/) is an open standard
data interchange format. It is lightweight, easy for humans to read and write,
and language independent.

Note that unlike most other JSON libraries, YAJL does not provide or impose
an in-memory data structure representation of the JSON data. That is left to
higher-level application code through custom parsing event callback functions.

Also included in YAJL-Fort is a module that defines data structures for
representing arbitrary JSON data, and procedures built on the YAJL interface
for populating the data structures with JSON data read from a file or string.

Documentation for building and using YAJL-Fort is at
[ReadTheDocs](http://yajl-fort.readthedocs.io/)

The code should compile with any compiler that supports the Fortran 2018
standard; NAG nagfor, Intel oneAPI ifx, gfortran, LLVM flang are all known
to work, for example.
