module parser_test_callbacks
  use yajl_fort
  implicit none

  type, extends(fyajl_callbacks) :: recorder
    character(:), allocatable :: trace
    integer :: events = 0, stop_at = -1
    logical :: keep_trace = .true.
  contains
    procedure :: start_map, end_map, map_key, null_value, logical_value
    procedure :: integer_value, double_value, string_value, start_array, end_array
  end type recorder

contains

  integer function record (this, event) result(code)
    class(recorder), intent(inout) :: this
    character(*), intent(in) :: event

    this%events = this%events + 1
    if (this%keep_trace) this%trace = this%trace // event // '|'
    code = FYAJL_CONTINUE_PARSING
    if (this%events == this%stop_at) code = FYAJL_TERMINATE_PARSING
  end function record

  integer function start_map (this) result(code)
    class(recorder) :: this
    code = record(this, '{')
  end function start_map

  integer function end_map (this) result(code)
    class(recorder) :: this
    code = record(this, '}')
  end function end_map

  integer function start_array (this) result(code)
    class(recorder) :: this
    code = record(this, '[')
  end function start_array

  integer function end_array (this) result(code)
    class(recorder) :: this
    code = record(this, ']')
  end function end_array

  integer function null_value (this) result(code)
    class(recorder) :: this
    code = record(this, 'null')
  end function null_value

  integer function logical_value (this, value) result(code)
    class(recorder) :: this
    logical, intent(in) :: value

    if (value) then
      code = record(this, 'true')
    else
      code = record(this, 'false')
    end if
  end function logical_value

  integer function integer_value (this, value) result(code)
    class(recorder) :: this
    integer(FYAJL_INTEGER_KIND), intent(in) :: value
    character(24) :: number

    if (this%keep_trace) then
      write(number, '(i0)') value
      code = record(this, 'I' // trim(number))
    else
      code = record(this, '')
    end if
  end function integer_value

  integer function double_value (this, value) result(code)
    class(recorder) :: this
    real(FYAJL_REAL_KIND), intent(in) :: value
    code = record(this, real_event(value))
  end function double_value

  function real_event (value) result(event)
    real(FYAJL_REAL_KIND), intent(in) :: value
    character(17) :: event

    write(event, '("R",z16.16)') transfer(value, 0_FYAJL_INTEGER_KIND)
  end function real_event

  integer function map_key (this, value) result(code)
    class(recorder) :: this
    character(*), intent(in) :: value
    code = record(this, 'K' // value)
  end function map_key

  integer function string_value (this, value) result(code)
    class(recorder) :: this
    character(*), intent(in) :: value
    code = record(this, 'S' // value)
  end function string_value

end module parser_test_callbacks

program native_parser_test
  use, intrinsic :: iso_fortran_env, only: error_unit
  use yajl_fort
  use parser_test_callbacks, only: recorder, real_event
  implicit none

  character, parameter :: lf = achar(10), cr = achar(13), tab = achar(9), bs = achar(92)
  integer, parameter :: comments = FYAJL_ALLOW_COMMENTS, bang = FYAJL_ALLOW_BANG_COMMENTS, &
      trailing = FYAJL_ALLOW_TRAILING_COMMAS, point = FYAJL_ALLOW_LEADING_DECIMAL_POINT
  integer, parameter :: garbage = FYAJL_ALLOW_TRAILING_GARBAGE, multiple = FYAJL_ALLOW_MULTIPLE_DOCUMENTS, &
      partial = FYAJL_ALLOW_PARTIAL_DOCUMENT
  character(32) :: stream_argument
  integer :: blocks

  if (command_argument_count() > 0) then
    call get_command_argument(1, stream_argument)
    read(stream_argument, *) blocks
    call stream_test(blocks)
  else
    call partition_tests()
    call status_tests()
    call trailing_garbage_tests()
    call document_option_tests()
    call unicode_tests()
    call diagnostic_tests()
    call buffer_and_depth_tests()
    call json_module_tests()
    call stream_test(2000)
  end if

contains

  subroutine check (condition, message)
    logical, intent(in) :: condition
    character(*), intent(in) :: message

    if (condition) return
    write(error_unit, '(a)') message
    error stop 1
  end subroutine check

  subroutine assert_ok (parser, stat)
    type(fyajl_parser), intent(in) :: parser
    type(fyajl_status), intent(in) :: stat

    call check(stat == FYAJL_STATUS_OK, fyajl_get_error(parser))
  end subroutine assert_ok

  subroutine partition_tests ()
    character(*), parameter :: quoted = '"' // bs // '"' // bs // bs // bs // '/' // &
        bs // 'b' // bs // 'f' // bs // 'n' // bs // 'r' // bs // 't' // '  "'
    character(*), parameter :: decoded = '"' // bs // '/' // achar(8) // achar(12) // lf // cr // tab // '  '
    character(16), parameter :: malformed(*) = [character(16) :: &
        '', 'nul', 'nullx', 'trUe', 'false true', '[]0', '[}', '[,]', '[1,]', '[1,,2]', &
        '[1 2]', '[1:', '[1', '{"a"}', '{"a":}', '{"a":1,}', '{"a":1', '{a:1}', &
        '+1', '01', '-01', '0x1', '5.', '1e', '1e+-2', '1D0', '1_8', 'NaN', 'Infinity', &
        '.5', '-.5', '.', '-.', '/*x*/1', '1//x', '1!x']

    call verify_partitions('{"a": [0,-1,3.5,1e2,true,false,null,{},[],""],"a":' // quoted // &
        '," ": "a  ","": "b"}', &
        '{|Ka|[|I0|I-1|' // real_event(3.5_FYAJL_REAL_KIND) // '|' // real_event(100.0_FYAJL_REAL_KIND) // &
        '|true|false|null|{|}|[|]|S|]|Ka|S' // decoded // '|K |Sa  |K|Sb|}|')
    call verify_partitions('42', 'I42|')
    call verify_partitions('null', 'null|')
    call verify_partitions('true', 'true|')
    call verify_partitions('false', 'false|')
    call verify_partitions('""', 'S|')
    call verify_partitions('1e-999', real_event(0.0_FYAJL_REAL_KIND) // '|')
    call verify_partitions('[-9223372036854775808,9223372036854775807]', &
        '[|I-9223372036854775808|I9223372036854775807|]|')
    call verify_partitions('9223372036854775808')
    call verify_partitions('-9223372036854775809')
    call verify_partitions('1e999')
    call verify_partitions('"' // bs // 'q"')
    call verify_partitions('"' // bs)
    call verify_partitions('"open')
    call verify_partitions('"a' // achar(0) // '"')
    call verify_partitions('"a' // lf // '"')
    call verify_partitions('[1,2]', '[|I1|I2|]|')
    call verify_partitions('["//","/*","!"]', '[|S//|S/*|S!|]|', [comments, bang])
    call verify_partitions('// a' // cr // lf // '42 /* b **/ // EOF', 'I42|', [comments])
    call verify_partitions('!start' // cr // 'true !EOF', 'true|', [bang])
    call verify_partitions('[1/* comment */ 2]', options=[comments])
    call verify_partitions('[1/* comment */e2]', options=[comments])
    call verify_partitions('[tr/* comment */ue]', options=[comments])
    call verify_partitions('42/* unterminated *', options=[comments])
    call verify_partitions('42/', options=[comments])
    call verify_partitions('42/ ', options=[comments])
    call verify_partitions('42!x', options=[comments])
    call verify_partitions('42//x', options=[bang])
    call verify_partitions('[1,{"x":2,},]', '[|I1|{|Kx|I2|}|]|', [trailing])
    call verify_partitions('[,]', options=[trailing])
    call verify_partitions('[1,,]', options=[trailing])
    call verify_partitions('{,}', options=[trailing])
    call verify_partitions('{"a":,}', options=[trailing])
    call verify_partitions('[.5,-.5,.5e-3]', '[|' // real_event(0.5_FYAJL_REAL_KIND) // '|' // &
        real_event(-0.5_FYAJL_REAL_KIND) // '|' // real_event(0.0005_FYAJL_REAL_KIND) // '|]|', [point])
    call verify_partitions('.', options=[point])
    call verify_partitions('-.', options=[point])
    call verify_partitions('5.', options=[point])
    call verify_partitions('+.5', options=[point])
    call verify_partitions('[/*start*/ .5, !last' // cr // lf // '] // EOF', &
        '[|' // real_event(0.5_FYAJL_REAL_KIND) // '|]|', [comments, bang, trailing, point])
    block
      integer :: i
      do i = 1, size(malformed)
        call verify_partitions(trim(malformed(i)))
      end do
    end block
  end subroutine partition_tests

  subroutine verify_partitions (input, expected, options)
    character(*), intent(in) :: input
    character(*), intent(in), optional :: expected
    integer, intent(in), optional :: options(:)
    character(:), allocatable :: reference
    integer :: split, i, j, p, seed
    integer :: sizes(len(input))

    call partition_trace(input, [len(input)], reference, present(expected), options)
    if (present(expected)) call check(reference == expected, 'Unexpected event trace for ' // input)

    do split = 0, len(input)
      call compare_trace(input, [split, 0, len(input) - split], reference, present(expected), options)
    end do
    sizes = 1
    call compare_trace(input, sizes, reference, present(expected), options)

    seed = 11
    do i = 1, 6
      p = 0
      j = 0
      do while (p < len(input))
        seed = modulo(25173*seed + 13849, 65536)
        j = j + 1
        sizes(j) = min(len(input) - p, 1 + modulo(seed, 11))
        p = p + sizes(j)
      end do
      call compare_trace(input, sizes(:j), reference, present(expected), options)
    end do
  end subroutine verify_partitions

  subroutine compare_trace (input, partition, reference, valid, options)
    character(*), intent(in) :: input, reference
    integer, intent(in) :: partition(:)
    logical, intent(in) :: valid
    integer, intent(in), optional :: options(:)
    character(:), allocatable :: trace

    call partition_trace(input, partition, trace, valid, options)
    call check(trace == reference, 'Event trace changed with partition for ' // input)
  end subroutine compare_trace

  subroutine partition_trace (input, sizes, trace, valid, options)
    character(*), intent(in) :: input
    integer, intent(in) :: sizes(:)
    character(:), allocatable, intent(out) :: trace
    logical, intent(in) :: valid
    integer, intent(in), optional :: options(:)
    type(fyajl_parser) :: parser
    type(recorder), target :: callbacks
    type(fyajl_status) :: stat
    integer :: i, start, finish

    callbacks%trace = ''
    call parser%init(callbacks)
    if (present(options)) then
      do i = 1, size(options)
        call parser%set_option(options(i), stat)
        call assert_ok(parser, stat)
      end do
    end if

    stat = FYAJL_STATUS_OK
    start = 1
    do i = 1, size(sizes)
      finish = start + sizes(i) - 1
      call parser%parse(input(start:finish), stat)
      if (stat /= FYAJL_STATUS_OK) exit
      call check(parser%bytes_consumed() == sizes(i), 'Incorrect number of consumed bytes')
      start = finish + 1
    end do
    if (stat == FYAJL_STATUS_OK) call parser%complete_parse(stat)

    if (valid) then
      call assert_ok(parser, stat)
    else
      call check(stat == FYAJL_STATUS_ERROR, 'Malformed JSON accepted: ' // input)
    end if
    trace = callbacks%trace
  end subroutine partition_trace

  subroutine status_tests ()
    type(fyajl_parser) :: parser, other, copy
    type(fyajl_status) :: stat
    type(recorder), target :: callbacks, separate
    character(*), parameter :: input = '[{"x":42},null]'
    integer, parameter :: consumed(*) = [1, 2, 5, 8, 9, 14, 15]
    integer :: i

    call parser%parse('', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Uninitialized parser accepted input')

    do i = 1, size(consumed)
      callbacks%trace = ''
      callbacks%events = 0
      callbacks%stop_at = i
      call parser%init(callbacks)
      call parser%parse(input, stat)
      call check(stat == FYAJL_STATUS_CLIENT_CANCELED, 'Callback cancellation status')
      call check(parser%bytes_consumed() == consumed(i), 'Incorrect cancellation byte count')
      call check(callbacks%events == i, 'Extra event after callback canceled')
      call parser%complete_parse(stat)
      call check(stat == FYAJL_STATUS_CLIENT_CANCELED .and. callbacks%events == i, 'Canceled completion')
      call parser%parse('[]', stat)
      call check(stat == FYAJL_STATUS_CLIENT_CANCELED .and. callbacks%events == i, 'Canceled parser resumed')
      call check(parser%bytes_consumed() == 0, 'Canceled parser consumed bytes')
      call check(index(fyajl_get_error(parser), 'Client canceled') == 1, 'Missing cancellation diagnostic')
    end do

    callbacks%trace = ''
    callbacks%events = 0
    callbacks%stop_at = 1
    call parser%init(callbacks)
    call parser%parse('42', stat)
    call assert_ok(parser, stat)
    call parser%complete_parse(stat)
    call check(stat == FYAJL_STATUS_CLIENT_CANCELED .and. callbacks%events == 1, 'Cancellation at completion')
    call check(parser%bytes_consumed() == 2, 'Completion changed parse byte count')
    callbacks%stop_at = -1

    call parser%init(callbacks)
    call parser%parse('', stat)
    call assert_ok(parser, stat)
    call parser%set_option(comments, stat)
    call assert_ok(parser, stat)
    call parser%unset_option(comments, stat)
    call assert_ok(parser, stat)
    call parser%parse('/*x*/42', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'unset_option had no effect')

    call parser%init(callbacks)
    call parser%set_option(-1, stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Unsupported option was accepted')
    call check(index(fyajl_get_error(parser), 'Unsupported') == 1, 'Unsupported option diagnostic missing')
    call parser%init(callbacks)
    call parser%set_option(-1)
    call parser%parse('[]', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Unchecked unsupported option did not produce a parser error')
    call parser%init(callbacks)
    call parser%parse('[', stat)
    call assert_ok(parser, stat)
    call parser%set_option(comments, stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Parser options changed after parsing started')

    callbacks%trace = ''
    separate%trace = ''
    call parser%init(callbacks)
    call other%init(separate)
    call parser%parse('[1', stat)
    call assert_ok(parser, stat)
    call other%parse('true', stat)
    call assert_ok(other, stat)
    copy = parser
    call parser%parse(']', stat)
    call assert_ok(parser, stat)
    call other%complete_parse(stat)
    call assert_ok(other, stat)
    call parser%complete_parse(stat)
    call assert_ok(parser, stat)
    call parser%complete_parse(stat)
    call assert_ok(parser, stat)
    call copy%parse('2]', stat)
    call assert_ok(copy, stat)
    call copy%complete_parse(stat)
    call assert_ok(copy, stat)
    call check(callbacks%trace == '[|I1|]|I12|]|', 'Parser assignment did not copy parsing state')
    call check(separate%trace == 'true|', 'Independent parser interfered with callbacks')
    call parser%parse('null', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Completed parser accepted another document')
  end subroutine status_tests

  subroutine trailing_garbage_tests ()
    type(fyajl_parser) :: parser
    type(fyajl_status) :: stat
    type(recorder), target :: callbacks

    call verify_trailing_garbage(' {"x":[1,true]}', ' /*' // achar(0), '{|Kx|[|I1|true|]|}|')
    call verify_trailing_garbage('"x"', '"unfinished', 'Sx|')
    call verify_trailing_garbage('true', 'x', 'true|')
    call verify_trailing_garbage('42', 'x', 'I42|')
    call verify_trailing_garbage('1.25e2', 'x', real_event(125.0_FYAJL_REAL_KIND) // '|')
    call verify_trailing_garbage('42', '', 'I42|')
    call verify_partitions('[truex]', options=[garbage])
    call verify_partitions('[42x]', options=[garbage])
    call verify_partitions('1e+x', options=[garbage])
    call verify_partitions('[1', options=[garbage])

    callbacks%trace = ''
    call parser%init(callbacks)
    call parser%set_option(garbage, stat)
    call assert_ok(parser, stat)
    call parser%unset_option(garbage, stat)
    call assert_ok(parser, stat)
    call parser%parse('[]x', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'unset_option did not restore trailing garbage rejection')

    callbacks%trace = ''
    callbacks%events = 0
    callbacks%stop_at = 1
    call parser%init(callbacks)
    call parser%set_option(garbage, stat)
    call assert_ok(parser, stat)
    call parser%parse('truex', stat)
    call check(stat == FYAJL_STATUS_CLIENT_CANCELED, 'Trailing garbage suppressed callback cancellation')
    call check(parser%bytes_consumed() == 4, 'Cancellation consumed part of the trailing garbage')
  end subroutine trailing_garbage_tests

  subroutine verify_trailing_garbage (prefix, suffix, expected)
    character(*), intent(in) :: prefix, suffix, expected
    character(len(prefix)+len(suffix)) :: input
    type(fyajl_parser) :: parser
    type(fyajl_status) :: stat
    type(recorder), target :: callbacks
    integer :: split

    input = prefix // suffix
    do split = 0, len(input)
      callbacks%trace = ''
      call parser%init(callbacks)
      call parser%set_option(garbage, stat)
      call assert_ok(parser, stat)
      call parser%parse(input(:split), stat)
      call assert_ok(parser, stat)
      call check(parser%bytes_consumed() == min(split, len(prefix)), 'Wrong byte count in the first buffer')
      call parser%parse(input(split+1:), stat)
      call assert_ok(parser, stat)
      call check(parser%bytes_consumed() == max(0, len(prefix) - split), 'Wrong byte count in the second buffer')
      call parser%complete_parse(stat)
      call assert_ok(parser, stat)
      call check(callbacks%trace == expected, 'Unexpected event trace before trailing garbage: ' // input)
    end do
  end subroutine verify_trailing_garbage

  subroutine document_option_tests ()

    call verify_partitions('{"a":1} [2] true', '{|Ka|I1|}|[|I2|]|true|', [multiple])
    call verify_partitions('{}[]truefalse1null', '{|}|[|]|true|false|I1|null|', [multiple])
    call verify_partitions('[] {}', '[|]|{|}|', [multiple, garbage])
    call verify_partitions('[] garbage', options=[multiple, garbage])
    call verify_partitions('[]{}')
    call verify_partitions('', options=[multiple])
    call verify_partitions('[1] [2', options=[multiple])

    call verify_partitions('', '', [partial])
    call verify_partitions('[1,2', '[|I1|I2|', [partial])
    call verify_partitions('{"x":', '{|Kx|', [partial])
    call verify_partitions('"abc', '', [partial])
    call verify_partitions('/*abc*', '', [comments, partial])
    call verify_partitions('[1] [2', '[|I1|]|[|I2|', [multiple, partial])
    call verify_partitions('"abc' // bs, options=[partial])
    call verify_partitions('tru', options=[partial])
    call verify_partitions('1e', options=[partial])
    call verify_partitions('/', options=[comments, partial])
    call verify_partitions('[1,]', options=[partial])
    call verify_partitions('{]', options=[partial])

  end subroutine document_option_tests

  subroutine unicode_tests ()

    character(*), parameter :: u = bs // 'u'
    character(*), parameter :: e_acute = char(195) // char(169), euro = char(226) // char(130) // char(172), &
        clef = char(240) // char(157) // char(132) // char(158)
    character(*), parameter :: first_three_bytes = char(224) // char(160) // char(128), &
        first_four_bytes = char(240) // char(144) // char(128) // char(128), &
        last_four_bytes = char(244) // char(143) // char(191) // char(191)
    integer, parameter :: unchecked = FYAJL_DONT_VALIDATE_STRINGS
    character(6), parameter :: bad_utf8(*) = [character(6) :: &
        '"' // char(128) // '"', &                                 ! stray continuation
        '"' // char(192) // char(128) // '"', &                    ! overlong two-byte sequence
        '"' // char(224) // char(159) // char(191) // '"', &       ! overlong three-byte sequence
        '"' // char(237) // char(160) // char(128) // '"', &       ! encoded surrogate
        '"' // char(240) // char(143) // char(191) // char(191) // '"', &  ! overlong four-byte sequence
        '"' // char(244) // char(144) // char(128) // char(128) // '"', &  ! above U+10FFFF
        '"' // char(245) // char(128) // char(128) // char(128) // '"', &  ! invalid leading byte
        '"' // char(226) // char(130) // '"', &                    ! closing quote instead of continuation
        '"' // char(194) // 'x"']                                  ! ASCII instead of continuation
    type(fyajl_parser) :: parser
    type(fyajl_status) :: stat
    type(recorder), target :: callbacks
    integer :: i

    call verify_partitions('"' // u // '0041' // u // '0000B"', 'SA' // achar(0) // 'B|')
    call verify_partitions('{"' // u // '00e9":"' // u // '20AC' // u // 'D834' // u // 'dD1e"}', &
        '{|K' // e_acute // '|S' // euro // clef // '|}|')
    call verify_partitions('"' // u // '0800' // u // 'D800' // u // 'DC00' // u // 'DBFF' // u // 'DFFF"', &
        'S' // first_three_bytes // first_four_bytes // last_four_bytes // '|')
    call verify_partitions('{"' // e_acute // '":"' // euro // clef // '"}', '{|K' // e_acute // '|S' // euro // clef // '|}|')
    call verify_partitions('"' // first_three_bytes // first_four_bytes // last_four_bytes // '"', &
        'S' // first_three_bytes // first_four_bytes // last_four_bytes // '|')
    call verify_partitions('"' // repeat('x', 127) // u // 'D834' // u // 'DD1E"', &
        'S' // repeat('x', 127) // clef // '|')

    call verify_partitions('"' // u // '12x4"')
    call verify_partitions('"' // u // '123"')
    call verify_partitions('"' // u // '123', options=[unchecked, partial])
    call verify_partitions('"' // u // 'D800"')
    call verify_partitions('"' // u // 'D800', options=[partial])
    call verify_partitions('"' // u // 'D800' // bs, options=[partial])
    call verify_partitions('"' // u // 'D800' // bs // 'n"')
    call verify_partitions('"' // u // 'D800' // u // '0041"')
    call verify_partitions('"' // u // 'D800' // u // 'D800"')
    call verify_partitions('"' // u // 'DC00"', options=[unchecked])
    call verify_partitions('"' // achar(0) // '"', options=[unchecked])

    do i = 1, size(bad_utf8)
      call verify_partitions(trim(bad_utf8(i)))
    end do
    call verify_partitions('"' // char(194) // bs // 'n"')
    call verify_partitions('"' // char(226) // char(130), options=[partial])
    call verify_partitions('"' // char(226) // char(130), '', [partial, unchecked])
    call verify_partitions('"' // char(255) // u // '0041"', 'S' // char(255) // 'A|', [unchecked])
    call verify_partitions('{"' // char(255) // '":null}')
    call verify_partitions('{"' // char(255) // '":null}', '{|K' // char(255) // '|null|}|', [unchecked])

    callbacks%trace = ''
    call parser%init(callbacks)
    call parser%set_option(unchecked, stat)
    call assert_ok(parser, stat)
    call parser%unset_option(unchecked, stat)
    call assert_ok(parser, stat)
    call parser%parse('"' // char(255) // '"', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'unset_option did not restore UTF-8 validation')

  end subroutine unicode_tests

  subroutine diagnostic_tests ()
    type(fyajl_parser) :: parser
    type(fyajl_status) :: stat
    type(recorder), target :: callbacks
    character(:), allocatable :: message

    callbacks%trace = ''
    call parser%init(callbacks)
    call parser%parse('{' // cr, stat)
    call assert_ok(parser, stat)
    call parser%parse(lf // tab // '"a":[1,2, f', stat)
    call assert_ok(parser, stat)
    call parser%parse('oo, 3]}', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Malformed literal accepted')
    message = fyajl_get_error(parser)
    call check(index(message, '(line 2, byte column 12, byte 15)') > 0, message)
    call check(index(message, lf // bs // 't"a":[1,2, foo, 3]}' // lf // repeat(' ', 12) // '^') > 0, message)
    call check(index(fyajl_get_error(parser, .false.), lf) == 0, 'Brief diagnostic showed an excerpt')
    call check(fyajl_get_error(parser, .true., ['x']) == message, 'Legacy diagnostic buffer changed retained context')

    call parser%init(callbacks)
    call parser%parse('[1,', stat)
    call assert_ok(parser, stat)
    call parser%complete_parse(stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Truncated array accepted')
    message = fyajl_get_error(parser)
    call check(index(message, 'end of input') > 0 .and. index(message, lf // '[1,' // lf // '   ^') > 0, message)

    call parser%init(callbacks)
    call parser%parse('[1,]', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Trailing comma accepted by default')
    message = fyajl_get_error(parser)
    call check(index(message, lf // '[1,]' // lf // '   ^') > 0, message)

    call parser%init(callbacks)
    call parser%parse('"' // achar(0) // '"', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Unescaped zero byte accepted')
    message = fyajl_get_error(parser)
    call check(index(message, lf // '"' // bs // 'x00"' // lf // ' ^') > 0, message)

    call parser%init(callbacks)
    call parser%parse('"' // bs // 'u12', stat)
    call assert_ok(parser, stat)
    call parser%parse('x4"', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Malformed Unicode escape accepted')
    message = fyajl_get_error(parser)
    call check(index(message, 'hexadecimal digit') > 0 .and. index(message, ', byte 6)') > 0, message)
    call check(parser%bytes_consumed() == 0, 'Consumed an invalid hexadecimal digit')

    call parser%init(callbacks)
    call parser%parse('"' // char(224), stat)
    call assert_ok(parser, stat)
    call parser%parse(char(159) // char(191) // '"', stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Overlong UTF-8 accepted across buffers')
    message = fyajl_get_error(parser)
    call check(index(message, 'UTF-8 continuation byte') > 0 .and. index(message, ', byte 3)') > 0, message)
    call check(parser%bytes_consumed() == 0, 'Consumed an invalid UTF-8 continuation byte')

    call parser%init(callbacks)
    call parser%parse(repeat('9', 2048), stat)
    call assert_ok(parser, stat)
    call parser%complete_parse(stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Long overflowing integer accepted')
    message = fyajl_get_error(parser)
    call check(index(message, '(line 1, byte column 2049, byte 2049)') > 0, message)
    call check(index(message, lf // '...' // repeat('9', 64) // lf // repeat(' ', 67) // '^') > 0, message)
  end subroutine diagnostic_tests

  subroutine buffer_and_depth_tests ()
    type(fyajl_parser) :: parser
    type(fyajl_status) :: stat
    type(recorder), target :: callbacks
    character :: buffer(6)
    character(:), allocatable :: long_string

    callbacks%trace = ''
    call parser%init(callbacks)
    buffer = ['"', 'x', 'a', 'x', ' ', 'x']
    call parser%parse(buffer(::2), stat)
    call assert_ok(parser, stat)
    buffer = 'x'
    call parser%parse(buffer(:0), stat)
    call assert_ok(parser, stat)
    call check(parser%bytes_consumed() == 0, 'Empty array buffer consumed bytes')
    call parser%parse('"', stat)
    call assert_ok(parser, stat)
    call parser%complete_parse(stat)
    call assert_ok(parser, stat)
    call check(callbacks%trace == 'Sa |', 'Parser retained a reference to the input buffer')

    callbacks%trace = ''
    call parser%init(callbacks)
    long_string = repeat('a ', 50000)
    call parser%parse('"' // long_string, stat)
    call assert_ok(parser, stat)
    call parser%parse('"', stat)
    call assert_ok(parser, stat)
    call parser%complete_parse(stat)
    call assert_ok(parser, stat)
    call check(callbacks%trace == 'S' // long_string // '|', 'Long buffered string was corrupted')

    callbacks%keep_trace = .false.
    callbacks%events = 0
    call parser%init(callbacks)
    call parser%parse(repeat('[', 4096), stat)
    call assert_ok(parser, stat)
    call parser%parse(repeat(']', 4096), stat)
    call assert_ok(parser, stat)
    call parser%complete_parse(stat)
    call assert_ok(parser, stat)
    call check(callbacks%events == 8192, 'Deep nesting lost events')

    call parser%init(callbacks)
    call parser%parse(repeat('[', 4097), stat)
    call check(stat == FYAJL_STATUS_ERROR, 'Parser accepted nesting past its depth limit')
    call check(index(fyajl_get_error(parser), 'nesting depth') > 0, 'Missing depth limit diagnostic')
  end subroutine buffer_and_depth_tests

  subroutine json_module_tests ()
    use json, only: json_value, json_from_stream, json_from_string
    class(json_value), allocatable :: value
    character(:), allocatable :: message
    character(2) :: output
    integer :: unit, stat

    open(newunit=unit, status='scratch', access='stream', form='unformatted')
    write(unit) '[1] 2'
    rewind(unit)
    call json_from_stream(unit, value, stat, message, bufsize=2)
    close(unit)
    call check(stat == 0 .and. allocated(value), 'json_from_stream rejected trailing input')

    call json_from_string('[1] 2', value, stat, message)
    call check(stat /= 0, 'json_from_string accepted trailing input')
    call check(index(message, 'after the top-level JSON value') > 0, message)

    call json_from_string('{"a":1,"a":2}', value, stat, message)
    call check(stat /= 0, 'JSON tree accepted a duplicate key')
    call check(index(message, 'Client canceled') == 1, message)
    call check(index(message, 'object member with this name already exists') > 0, message)

    call json_from_string('{"' // bs // 'u00e9":1,"' // char(195) // char(169) // '":2}', value, stat, message)
    call check(stat /= 0, 'JSON tree treated an escaped key and its UTF-8 form as distinct')
    call check(index(message, 'object member with this name already exists') > 0, message)

    call json_from_string('42', value, stat, message)
    call check(stat == 0 .and. allocated(value), 'JSON tree reader failed')
    open(newunit=unit, status='scratch', form='formatted')
    call value%write(unit)
    rewind(unit)
    read(unit, '(a)') output
    close(unit)
    call check(output == '42', 'JSON tree writer failed')
  end subroutine json_module_tests

  subroutine stream_test (blocks)
    integer, intent(in) :: blocks
    integer, parameter :: values_per_block = 128
    character(*), parameter :: chunk = repeat('0,', values_per_block)
    type(fyajl_parser) :: parser
    type(fyajl_status) :: stat
    type(recorder), target :: callbacks
    integer :: i

    callbacks%keep_trace = .false.
    call parser%init(callbacks)
    call parser%parse('[', stat)
    call assert_ok(parser, stat)
    do i = 1, blocks
      call parser%parse(chunk, stat)
      call assert_ok(parser, stat)
    end do
    call parser%parse('0]', stat)
    call assert_ok(parser, stat)
    call parser%complete_parse(stat)
    call assert_ok(parser, stat)
    call check(callbacks%events == blocks*values_per_block + 3, 'Large stream lost events')
  end subroutine stream_test

end program native_parser_test
