YAJL-Fort: A Streaming JSON Parser for Fortran
==================================================

YAJL-Fort provides an event-driven JSON parser written in Fortran 2018.
`JSON <http://www.json.org/>`_ is an open standard data interchange format.
It is light weight, flexible, easy for humans to read and write, and language
independent.

Applications supply chunks of input and use type-bound callbacks to process
parsing events or populate their own in-memory data structures.

Also included in YAJL-Fort is a module that defines data structures for
representing JSON data, and procedures for populating those data structures
from a file or string.

YAJL-Fort is open source software, distributed under the :doc:`MIT license <license>`.

Get YAJL-Fort on GitHub: https://github.com/nncarlson/yajl-fort

.. toctree::
   :maxdepth: 1
   :caption: Contents:

   build
   yajl_fort
   json

.. Indices and tables
   ==================
   * :ref:`genindex`
   * :ref:`modindex`
   * :ref:`search`
