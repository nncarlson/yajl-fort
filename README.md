YAJL-Fort: A Streaming JSON Parser for Fortran
==================================================
YAJL-Fort provides an event-driven JSON parser written in Fortran 2018.
Applications supply chunks of input and handle parsing events through
type-bound callbacks. The library builds with a Fortran compiler and CMake.

The parser accepts optional comments, trailing commas, and leading decimal
points. This version decodes ordinary JSON escapes and passes through literal
non-ASCII bytes. Unicode escapes and UTF-8 validation are deferred.

Also included in YAJL-Fort is a module that defines data structures for
representing JSON data, and procedures for populating the data structures
from a file or string. The `json` module also retains its tree output bindings.
The former `fyajl_emitter` API has been removed.

Documentation for building and using YAJL-Fort is at
[ReadTheDocs](http://yajl-fort.readthedocs.io/)

The code targets Fortran 2018.
