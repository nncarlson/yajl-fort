.. _yajl_fort:

====================
The yajl_fort module
====================

The ``yajl_fort`` module is an event-driven JSON parser written in
Fortran 2018. Applications feed it successive input buffers and handle
events with type-bound callbacks. Callbacks can populate application
data structures or reject input that violates application rules.

Synopsis
========
.. code-block:: fortran

   use yajl_fort

Derived types
  ``fyajl_callbacks`` (abstract), ``fyajl_parser``, ``fyajl_status``
Functions
  ``fyajl_get_error``, ``fyajl_status_to_string``
Parameters
  * callback return:
    ``FYAJL_CONTINUE_PARSING``,
    ``FYAJL_TERMINATE_PARSING``
  * kind:
    ``FYAJL_INTEGER_KIND``,
    ``FYAJL_REAL_KIND``
  * parser return:
    ``FYAJL_STATUS_OK``,
    ``FYAJL_STATUS_ERROR``,
    ``FYAJL_STATUS_CLIENT_CANCELED``
  * option:
    ``FYAJL_ALLOW_COMMENTS``,
    ``FYAJL_DONT_VALIDATE_STRINGS``,
    ``FYAJL_ALLOW_BANG_COMMENTS``,
    ``FYAJL_ALLOW_TRAILING_GARBAGE``,
    ``FYAJL_ALLOW_MULTIPLE_DOCUMENTS``,
    ``FYAJL_ALLOW_PARTIAL_DOCUMENT``,
    ``FYAJL_ALLOW_TRAILING_COMMAS``,
    ``FYAJL_ALLOW_LEADING_DECIMAL_POINT``

Parser callback functions
=========================
JSON overview
-------------
The JSON data language is quite simple.  It is built on two basic data
structures.  An *array* is an ordered list of comma-separated *values*
enclosed in brackets (``[`` and ``]``).  An *object* is an unordered list of
comma-separated *name* ``:`` *value* pairs enclosed in braces (``{`` and ``}``).
A *name* is a string enclosed in double quotes, and a *value* is one of
the following: a string in double quotes, a number (integer or real), a
boolean literal (``true`` or ``false``), the literal ``null``, or an *object*
or *array*. Note how the data structures can be nested. Whitespace is
insignificant except in strings. At the outermost level, what is considered
valid JSON text varies between the several standard documents, and it comes
down to a matter of agreement between the producer and consumer of the data.
Originally it was required to be an *object* or *array*, but more recently
any JSON *value* is considered valid. The parser accepts any top-level value.
See this `blog post <https://www.mattlunn.me.uk/blog/2014/01/what-is-the-minimum-valid-json/>`_
for a discussion of the issue, and http://www.json.org for a detailed
description of the JSON syntax.

The callbacks derived type
--------------------------
Extend the abstract type ``fyajl_callbacks`` to define the callbacks.
Its type-bound procedures receive the same object, which can store
application-defined context between events.

.. code-block:: fortran

   type, abstract :: fyajl_callbacks
   contains
     procedure(cb_no_args), deferred :: start_map
     procedure(cb_no_args), deferred :: end_map
     procedure(cb_string),  deferred :: map_key
     procedure(cb_no_args), deferred :: null_value
     procedure(cb_logical), deferred :: logical_value
     procedure(cb_integer), deferred :: integer_value
     procedure(cb_double),  deferred :: double_value
     procedure(cb_string),  deferred :: string_value
     procedure(cb_no_args), deferred :: start_array
     procedure(cb_no_args), deferred :: end_array
   end type fyajl_callbacks

Application code extends this type, adding the desired context data
components and providing concrete implementations of the callback functions.
The required interfaces for the deferred type bound callback functions are:

.. code-block:: fortran

   integer function cb_no_args(this)
     class(fyajl_callbacks) :: this
   integer function cb_integer(this, value)
     class(fyajl_callbacks) :: this
     integer(FYAJL_INTEGER_KIND), intent(in) :: value
   integer function cb_double(this, value)
     class(fyajl_callbacks) :: this
     real(FYAJL_REAL_KIND), intent(in) :: value
   integer function cb_logical(this, value)
     class(fyajl_callbacks) :: this
     logical, intent(in) :: value
   integer function cb_string(this, value)
     class(fyajl_callbacks) :: this
     character(*), intent(in) :: value

Callbacks return ``FYAJL_CONTINUE_PARSING`` or ``FYAJL_TERMINATE_PARSING``.
Termination stops parsing immediately with ``FYAJL_STATUS_CLIENT_CANCELED``.
Applications may store their own explanation in the callback object.
Already delivered events remain in effect. ``FYAJL_INTEGER_KIND`` and
``FYAJL_REAL_KIND`` are ``int64`` and ``real64`` from ``iso_fortran_env``.

:``start_map``:
    called when a ``{`` is parsed, marking the start of an *object*
:``end_map``:
    called when a ``}`` is parsed, marking the end of an *object*.
:``start_array``:
    called when a ``[`` is parsed, marking the start of an *array*.
:``end_array``:
    called when a ``]`` is parsed, marking the end of an *array*.
:``map_key``:
    called when the *name* of a *name* ``:`` *value* pair is parsed,
    and the parsed name string is passed to the function.
:``integer_value``:
    called when an integer *value* is parsed, and the value is passed
    to the function.
:``double_value``:
    called when a real *value* is parsed, and the value is passed to
    the function.
:``string_value``:
    called when a string *value* is parsed, and the value is passed
    to the function.
:``logical_value``:
    called when the *value* token ``true`` or ``false`` is parsed, and
    the corresponding Fortran logical value is passed to the function.
:``null_value``:
    called when the *value* token ``null`` is parsed.

Object members are reported in encounter order, including duplicate keys.
Strings and keys are delivered with their exact decoded lengths, including
trailing spaces. Copy a string argument during the callback if the application
needs it afterward.

Parsing
=======

Extend ``fyajl_callbacks``, implement its deferred bindings, then create
a callback object and initialize the parser with it.

.. code-block:: fortran

   type(my_callbacks), target :: callbacks
   type(fyajl_parser) :: parser
   type(fyajl_status) :: stat

   call parser%init(callbacks)
   call parser%parse(buffer, stat)
   ! Check stat after each chunk.
   call parser%complete_parse(stat)

The application owns the callback object. Declare it with ``target`` and
keep it alive while the parser uses it. The parser's allocatable storage is
released automatically. Intrinsic assignment copies parsing state and retains
a reference to the same callback object. To use separate callback state,
initialize each parser with its own object. Calls on a single parser must
not overlap or be made recursively from its callbacks.

``buffer`` may be a scalar default-character string or a rank-one array of
length-one default characters. Chunks may end at any byte, and callers may
reuse the buffer after each call. An empty buffer has no effect on an
initialized, active parser.

Call ``complete_parse`` to signal end of input. Completion can deliver a
final bare number or literal. By default, successful completion requires
exactly one complete value followed only by whitespace or enabled comments.
Repeated completion returns the same terminal status. Call ``init`` before starting
another document after completion, error, or cancellation. Initialization
also resets all options.

``parser%bytes_consumed()`` gives the number of bytes accepted by the scanner
in the latest ``parse`` call. It includes recognized bytes that led to grammar
errors or cancellation, such as a closing quote. A rejected lexical byte or
an unconsumed delimiter is excluded. Completion leaves the latest count in
place.

Error handling
--------------

``parse`` and ``complete_parse`` return a ``type(fyajl_status)`` that can be
compared with ``==`` and ``/=``.

``FYAJL_STATUS_OK``
  The call succeeded.
``FYAJL_STATUS_ERROR``
  The parser encountered an error.
``FYAJL_STATUS_CLIENT_CANCELED``
  A callback returned ``FYAJL_TERMINATE_PARSING``.

``fyajl_status_to_string(stat)`` describes a status code. Use
``fyajl_get_error(parser)`` for the parser's diagnostic. It includes a
message, one-based byte, line and byte column, and a bounded excerpt with a
caret. EOF errors mark the insertion position. Tabs and control bytes are
shown as escapes. Non-ASCII display width may differ from the byte column.
Pass ``verbose=.false.`` for just the message. The legacy third ``buffer``
argument is optional because source context is retained by the parser.

Parsing options
---------------

Configure each parser after initialization and before its first nonempty
input buffer.

.. code-block:: fortran

   call parser%set_option(option, stat)
   call parser%unset_option(option, stat)

All extensions default to off. The optional ``stat`` argument reports the
configuration status. An unsupported option or a late configuration call
puts the parser in the error state, including when ``stat`` is omitted.

``FYAJL_ALLOW_COMMENTS``
  Permit ``//`` line comments and non-nested ``/* ... */`` block comments.
``FYAJL_DONT_VALIDATE_STRINGS``
  Pass literal non-ASCII bytes through in strings and object keys without
  checking their UTF-8 encoding. Escape syntax, surrogate pairing, and the
  rules for unescaped control bytes still apply.
``FYAJL_ALLOW_BANG_COMMENTS``
  Permit ``!`` line comments.
``FYAJL_ALLOW_TRAILING_GARBAGE``
  Stop scanning at the end of the first complete top-level value. Bytes
  after that value in the same buffer or in later buffers are ignored and
  excluded from ``bytes_consumed()``. Call ``complete_parse`` as usual.
``FYAJL_ALLOW_MULTIPLE_DOCUMENTS``
  Parse successive top-level values in the same stream. Each value delivers
  the usual callbacks, so applications can use nesting depth to track value
  boundaries. Call ``complete_parse`` at the end of the stream. If both options
  are enabled, this takes precedence over ``FYAJL_ALLOW_TRAILING_GARBAGE``.
``FYAJL_ALLOW_PARTIAL_DOCUMENT``
  Allow end of input before a complete top-level value, including inside an
  open container, string, or block comment. Only completed tokens deliver
  callbacks. Invalid syntax and incomplete literals, numbers, escapes, and
  UTF-8 sequences under validation still cause errors.
``FYAJL_ALLOW_TRAILING_COMMAS``
  Permit one final comma in a nonempty array or object, such as ``[1,]``.
``FYAJL_ALLOW_LEADING_DECIMAL_POINT``
  Permit a decimal point without a preceding digit, as in ``.5``, ``-.5``,
  and ``.5e-3``.

Comments can appear wherever whitespace is allowed. A line comment ends at
LF, CRLF, CR, or EOF. CRLF counts as one line ending.

Encoding, numbers, and limits
-----------------------------

The parser assumes eight-bit default character storage that preserves input
bytes. Syntax is recognized using ASCII. String and object-key callbacks
receive UTF-8 bytes. The parser decodes JSON escapes including ``\uXXXX``,
combines UTF-16 surrogate pairs, and preserves an embedded zero byte from
``\u0000``. It rejects unpaired surrogates and unescaped control bytes.
Literal UTF-8 is validated by default. The parser measures string lengths
and source positions in bytes.

Numbers with a decimal point or exponent use the real callback. Other
numbers use the integer callback. After syntax validation, the parser uses
Fortran formatted input for conversion and rejects integer overflow and
failed or non-finite real conversions. A finite subnormal or zero result from
underflow is accepted when the compiler's conversion succeeds.

The parser permits up to 4096 nested containers and 64 MiB per decoded
string, decoded key, or number token. Storage grows with the deepest
nesting and largest buffered token. Diagnostic source context is bounded.

Examples
========
In addition to the simple example presented below, here are some links to
genuine uses of ``yajl_fort``:

* The :ref:`json module <json-module>` included in YAJL-Fort defines
  structures for in-memory representation of arbitrary JSON data, and
  procedures for populating the structures with JSON data read from a file
  or string using ``yajl_fort``.

* The ``parameter_list_type`` module from the `Petaca library
  <https://github.com/nncarlson/petaca>`_ defines a hierarchical data structure
  that is very similar to JSON, but that is much better suited to Fortran use.
  A subset of JSON maps naturally to this data structure, and the
  `parameter_list_json
  <https://github.com/nncarlson/petaca/blob/master/src/parameter_list_json.F90>`_
  module provides procedures built on ``yajl_fort`` for populating this
  structure with JSON data read from a file or string. This illustrates a
  major advantage of the customized callback approach, in that the callbacks
  implement the grammar of this JSON subset so that syntax errors are
  detected promptly during parsing.

A JSON white space stripper
---------------------------
This simple program reads JSON text from a file, strips all insignificant
white space from it, including newlines, and writes the result to standard
output. Somewhat contrived, but it serves to illustrate how to use
``yajl_fort`` in a complete program. No in-memory representation of the JSON
data is needed in this case; it is streamed to the output as it is being
parsed. The only slightly complicated aspect, requiring some context data,
is keeping track of when the ``,`` separator needs to be written.
The source for this example is in `test/strip.f90
<https://github.com/nncarlson/yajl-fort/blob/master/test/strip.f90>`_

The module ``strip_cb_type`` defines the callback structure. The callback
functions merely echo their respective token to the output. However the
``*_value`` and ``map_key`` functions must first write a ``,`` if the value
follows a value in an array list, or if the key follows a key:value pair in
an object list.  The hierarchical structure of JSON means that at any moment
of the parsing there may be multiple array or object lists in the process of
being parsed.  To keep track for each list of whether a comma is needed or
not, we use a stack. Here we just use a fixed length logical array ``comma``
and an integer index ``top`` that points to the top of the stack. These are
the common context data shared by the callbacks.  The subroutines ``push``,
``pop``,  and ``write_comma`` take care of managing the stack.

.. code-block:: fortran

   module strip_cb_type

     use,intrinsic :: iso_fortran_env, only: output_unit
     use yajl_fort
     implicit none
     private

     type, extends(fyajl_callbacks), public :: strip_cb
       integer :: top = 1
       logical :: comma(99) = .false.
     contains
       procedure :: start_map
       procedure :: end_map
       procedure :: map_key
       procedure :: null_value
       procedure :: logical_value
       procedure :: integer_value
       procedure :: double_value
       procedure :: string_value
       procedure :: start_array
       procedure :: end_array
     end type

   contains

     subroutine push(this)
       class(strip_cb), intent(inout) :: this
       this%top = this%top + 1
       this%comma(this%top) = .false. ! start of new list
     end subroutine

     subroutine pop(this)
       class(strip_cb), intent(inout) :: this
       this%top = this%top - 1
     end subroutine

     subroutine write_comma(this, next)
       class(strip_cb), intent(inout) :: this
       logical, intent(in) :: next
       if (this%comma(this%top)) write(output_unit,'(",")',advance='no')
       this%comma(this%top) = next
     end subroutine

     integer function null_value(this) result(stat)
       class(strip_cb) :: this
       call write_comma(this, next=.true.)
       write(output_unit,'("null")',advance='no')
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function logical_value(this, value) result(stat)
       class(strip_cb) :: this
       logical, intent(in) :: value
       call write_comma(this, next=.true.)
       if (value) then
         write(output_unit,'("true")',advance='no')
       else
         write(output_unit,'("false")',advance='no')
       end if
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function integer_value(this, value) result(stat)
       class(strip_cb) :: this
       integer(fyajl_integer_kind), intent(in) :: value
       call write_comma(this, next=.true.)
       write(output_unit,'(i0)',advance='no') value
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function double_value(this, value) result(stat)
       class(strip_cb) :: this
       real(fyajl_real_kind), intent(in) :: value
       call write_comma(this, next=.true.)
       write(output_unit,'(g0)',advance='no') value
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function string_value(this, value) result(stat)
       class(strip_cb) :: this
       character(*), intent(in) :: value
       call write_comma(this, next=.true.)
       write(output_unit,'(3a)',advance='no') '"', value, '"'
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function map_key(this, value) result(stat)
       class(strip_cb) :: this
       character(*), intent(in) :: value
       call write_comma(this, next=.false.) ! no comma for next value
       write(output_unit,'(3a)',advance='no') '"', value, '":'
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function start_map(this) result(stat)
       class(strip_cb) :: this
       call write_comma(this, next=.true.)
       write(output_unit,'("{")',advance='no')
       call push(this)  ! starting new list
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function end_map(this) result(stat)
       class(strip_cb) :: this
       write(output_unit,'("}")',advance='no')
       call pop(this) ! finished this list
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function start_array(this) result(stat)
       class(strip_cb) :: this
       call write_comma(this, next=.true.)
       write(output_unit,'("[")',advance='no')
       call push(this) ! starting new list
       stat = FYAJL_CONTINUE_PARSING
     end function

     integer function end_array(this) result(stat)
       class(strip_cb) :: this
       write(output_unit,'("]")',advance='no')
       call pop(this) ! finished this list
       stat = FYAJL_CONTINUE_PARSING
     end function

   end module

The main program opens the file specified on the command line for unformatted
stream input, and then reads and parses buffer-sized chunks until the whole
file has been read. This is a pattern most any use of ``yajl_fort`` will
follow.

.. code-block :: fortran

   program strip_json

     use,intrinsic :: iso_fortran_env
     use yajl_fort
     use strip_cb_type
     implicit none

     integer :: ios, lun, last_pos, curr_pos, buflen
     character(64) :: arg
     character(:), allocatable :: file
     character :: buffer(64) ! intentionally small buffer for testing
     type(strip_cb), target :: callbacks
     type(fyajl_parser) :: parser
     type(fyajl_status) :: stat

     !! Get the file name from the command line
     if (command_argument_count() == 1) then
       call get_command_argument(1, arg)
       file = trim(arg)
     else
       call get_command(arg)
       write(error_unit,'(a)') 'usage: ' // trim(arg) // ' file'
       stop
     end if

     !! Open the file for stream input
     open(newunit=lun,file=file,action='read',access='stream')
     inquire(lun,pos=last_pos)

     !! Initialize the parser with our callback functions
     call parser%init(callbacks)
     call parser%set_option(FYAJL_ALLOW_COMMENTS)

     do
       !! Read the next chunk of the input file
       read(lun,iostat=ios) buffer
       if (ios /= 0 .and. ios /= iostat_end) then
         write(error_unit,'(a,i0)') 'read error: iostat=', ios
         exit
       end if

       !! Feed the chunk to the parser and check for errors.
       inquire(lun,pos=curr_pos)
       buflen = curr_pos - last_pos
       last_pos = curr_pos
       if (buflen > 0) then
         call parser%parse(buffer(:buflen), stat)
         if (stat /= FYAJL_STATUS_OK) then
           write(error_unit,'(a)') fyajl_get_error(parser)
           exit
         end if
       end if

       !! If there are no more chunks to read, tell the parser.
       if (ios == iostat_end) then
         call parser%complete_parse(stat)
         if (stat /= FYAJL_STATUS_OK) then
           write(error_unit,'(a)') fyajl_get_error(parser)
         end if
         exit
       end if
     end do
     close(lun)

   end program
