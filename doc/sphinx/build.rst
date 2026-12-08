Building
========

Prerequisites:

* CMake version 3.20.2 or newer.

* A compiler with support for Fortran 2018.

Clone the YAJL-Fort source repository with SSH::

  git clone git@github.com:nncarlson/yajl-fort.git

or with HTTPS::

  git clone https://github.com/nncarlson/yajl-fort.git

Set the ``FC`` environment variable if you want to select a Fortran compiler.
Then create a build directory and run ``cmake`` from the directory::

  cd yajl-fort
  mkdir build
  cd build
  cmake ..

The default is to configure a ``Release`` build. Some CMake variables you
might want to set on the ``cmake`` command line:

* ``CMAKE_BUILD_TYPE``: to specify a ``Debug`` build type, for example
* ``CMAKE_Fortran_FLAGS``: additional Fortran compiler flags
* ``CMAKE_INSTALL_PREFIX``: where to install the library and module files

Then compile the library and tests, and run the tests (all should pass)::

  make
  ctest

Then see the documentation for the :ref:`yajl_fort <yajl_fort>` and
:ref:`json <json-module>` modules and the examples therein.
