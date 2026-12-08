!!
!! YAJL_FORT -- Native streaming JSON parser with application callbacks.
!!
!! SPDX-License-Identifier: MIT
!!

module yajl_fort

  use, intrinsic :: iso_fortran_env, only: int64, real64
  implicit none
  private

  integer, parameter, public :: FYAJL_TERMINATE_PARSING = 0, FYAJL_CONTINUE_PARSING = 1
  integer, parameter, public :: FYAJL_INTEGER_KIND = int64, FYAJL_REAL_KIND = real64

  type, abstract, public :: fyajl_callbacks
  contains
    procedure(cb_no_args), deferred :: start_map, end_map, null_value, start_array, end_array
    procedure(cb_string), deferred :: map_key, string_value
    procedure(cb_logical), deferred :: logical_value
    procedure(cb_integer), deferred :: integer_value
    procedure(cb_double), deferred :: double_value
  end type fyajl_callbacks

  abstract interface
    integer function cb_no_args (this)
      import fyajl_callbacks
      class(fyajl_callbacks) :: this
    end function
    integer function cb_integer (this, value)
      import fyajl_callbacks, FYAJL_INTEGER_KIND
      class(fyajl_callbacks) :: this
      integer(FYAJL_INTEGER_KIND), intent(in) :: value
    end function
    integer function cb_double (this, value)
      import fyajl_callbacks, FYAJL_REAL_KIND
      class(fyajl_callbacks) :: this
      real(FYAJL_REAL_KIND), intent(in) :: value
    end function
    integer function cb_logical (this, value)
      import fyajl_callbacks
      class(fyajl_callbacks) :: this
      logical, intent(in) :: value
    end function
    integer function cb_string (this, value)
      import fyajl_callbacks
      class(fyajl_callbacks) :: this
      character(*), intent(in) :: value
    end function
  end interface

  type, public :: fyajl_status
    private
    integer :: value
  contains
    procedure, private :: status_eq, status_ne
    generic :: operator(==) => status_eq
    generic :: operator(/=) => status_ne
  end type fyajl_status

  type(fyajl_status), parameter, public :: FYAJL_STATUS_OK = fyajl_status(0), &
      FYAJL_STATUS_CLIENT_CANCELED = fyajl_status(1), FYAJL_STATUS_ERROR = fyajl_status(2)
  public :: fyajl_get_error, fyajl_status_to_string

  integer, parameter, public :: FYAJL_ALLOW_COMMENTS = 1, FYAJL_DONT_VALIDATE_STRINGS = 2, FYAJL_ALLOW_TRAILING_GARBAGE = 4, &
      FYAJL_ALLOW_MULTIPLE_DOCUMENTS = 8, FYAJL_ALLOW_PARTIAL_DOCUMENT = 16, FYAJL_ALLOW_BANG_COMMENTS = 32, &
      FYAJL_ALLOW_TRAILING_COMMAS = 64, FYAJL_ALLOW_LEADING_DECIMAL_POINT = 128

  integer, parameter :: uninitialized = 0, active = 1, completed = 2, failed = 3, canceled = 4
  integer, parameter :: root_value = 1, root_end = 2, object_first = 3, object_key = 4, &
      object_colon = 5, object_value = 6, object_next = 7, array_first = 8, array_value = 9, array_next = 10

  integer, parameter :: no_token = 0, map_open = 1, map_close = 2, array_open = 3, array_close = 4, &
      colon = 5, comma = 6, string_token = 7, number_token = 8, null_token = 9, true_token = 10, false_token = 11
  integer, parameter :: between_tokens = 0, after_slash = 1, line_comment = 2, block_comment = 3, &
      block_star = 4, in_string = 5, in_escape = 6, in_literal = 7, in_number = 8, &
      in_unicode = 9, expect_low_backslash = 10, expect_low_u = 11
  integer, parameter :: number_start = 1, number_minus = 2, number_zero = 3, number_whole = 4, &
      number_dot = 5, number_fraction = 6, number_e = 7, number_esign = 8, number_exponent = 9

  integer, parameter :: depth_limit = 4096, token_limit = 64 * 1024 * 1024
  integer, parameter :: excerpt_radius = 64, history_size = 2 * excerpt_radius
  integer, parameter :: high_surrogate_first = int(z'D800'), low_surrogate_first = int(z'DC00'), &
      low_surrogate_last = int(z'DFFF')
  character, parameter :: tab = achar(9), lf = achar(10), cr = achar(13), backslash = achar(92)

  type :: source_position
    integer(int64) :: byte = 1, line = 1, column = 1
  end type

  ! The scanner holds the state needed to turn a stream of bytes into JSON tokens.
  ! It can resume a partial token or comment in the next input buffer. Its reusable
  ! text buffer holds decoded string contents or the original spelling of a number.
  type :: scanner
    integer :: state = between_tokens
    logical :: allow_comments = .false., allow_bang_comments = .false., allow_leading_point = .false.
    logical :: validate_utf8 = .true.
    logical :: newline_pending = .false., token_after_newline = .false.
    type(source_position) :: token_start
    character(:), allocatable :: text  ! reusable token buffer
    integer :: length = 0, number_state = number_start
    integer :: unicode_unit = 0, unicode_digits = 0, high_surrogate = 0
    integer :: utf8_remaining = 0, utf8_min = 128, utf8_max = 191
    character(5) :: literal = ''
    integer :: literal_length = 0, literal_matched = 0, literal_token = no_token
    ! Scanner routines expect a blank message on entry. A nonblank message
    ! signals an error and causes the parser to stop scanning.
    character(128) :: message = ''
    type(source_position) :: error_at
  contains
    procedure :: scan_byte, scan_eof
    procedure :: start_token, scan_string, scan_number, finish_number, is_delimiter
    procedure :: scan_unicode, scan_utf8, append_utf8
    procedure :: append_byte, grow_text
  end type

  type, public :: fyajl_parser
    private
    class(fyajl_callbacks), pointer :: callbacks => null()
    integer :: state = uninitialized
    logical :: started = .false., allow_trailing_commas = .false.
    logical :: allow_trailing_garbage = .false.
    logical :: allow_multiple_documents = .false., allow_partial_document = .false.
    type(scanner) :: lexer
    integer :: root = root_value
    integer, allocatable :: stack(:)
    integer :: depth = 0, used = 0
    type(source_position) :: position, error_at
    logical :: previous_cr = .false.
    character :: history(history_size) = ' '
    character(128) :: message = ''
    character(8 * excerpt_radius + 8) :: excerpt = ''
    integer :: excerpt_length = 0, caret_offset = 0
  contains
    procedure :: init, complete_parse, set_option, unset_option, bytes_consumed
    procedure, private :: parse_string, parse_array
    generic :: parse => parse_string, parse_array
  end type

contains

  subroutine init(this, callbacks)
    class(fyajl_parser), intent(out) :: this
    class(fyajl_callbacks), intent(in), target :: callbacks
    this%callbacks => callbacks
    this%state = active
  end subroutine

  subroutine set_option(this, option, stat)
    class(fyajl_parser), intent(inout) :: this
    integer, intent(in) :: option
    type(fyajl_status), intent(out), optional :: stat
    call configure(this, option, .true., stat)
  end subroutine

  subroutine unset_option(this, option, stat)
    class(fyajl_parser), intent(inout) :: this
    integer, intent(in) :: option
    type(fyajl_status), intent(out), optional :: stat
    call configure(this, option, .false., stat)
  end subroutine

  subroutine configure(this, option, enable, stat)

    class(fyajl_parser), intent(inout) :: this
    integer, intent(in) :: option
    logical, intent(in) :: enable
    type(fyajl_status), intent(out), optional :: stat

    if (present(stat)) stat = FYAJL_STATUS_ERROR
    if (this%state == failed .or. this%state == canceled) return
    if (this%state == uninitialized) then
      call fail(this, 'Initialize the parser before configuring it.', this%position)
    else if (this%state /= active .or. this%started) then
      call fail(this, 'Set parser options before supplying input.', this%position)
    else
      select case (option)
      case (FYAJL_ALLOW_COMMENTS)
        this%lexer%allow_comments = enable
      case (FYAJL_DONT_VALIDATE_STRINGS)
        this%lexer%validate_utf8 = .not. enable
      case (FYAJL_ALLOW_TRAILING_GARBAGE)
        this%allow_trailing_garbage = enable
      case (FYAJL_ALLOW_MULTIPLE_DOCUMENTS)
        this%allow_multiple_documents = enable
      case (FYAJL_ALLOW_PARTIAL_DOCUMENT)
        this%allow_partial_document = enable
      case (FYAJL_ALLOW_BANG_COMMENTS)
        this%lexer%allow_bang_comments = enable
      case (FYAJL_ALLOW_TRAILING_COMMAS)
        this%allow_trailing_commas = enable
      case (FYAJL_ALLOW_LEADING_DECIMAL_POINT)
        this%lexer%allow_leading_point = enable
      case default
        call fail(this, 'Unsupported parser option.', this%position)
      end select
    end if
    if (this%state == failed) then
      call capture_excerpt(this, '', .false.)
    else if (present(stat)) then
      stat = FYAJL_STATUS_OK
    end if

  end subroutine configure

  subroutine parse_string(this, buffer, stat)
    class(fyajl_parser), intent(inout) :: this
    character(*), intent(in) :: buffer
    type(fyajl_status), intent(out) :: stat
    ! Sequence association views the scalar string as length-one characters.
    call parse_input(this, len(buffer, kind=int64), buffer, stat)
  end subroutine

  subroutine parse_array(this, buffer, stat)
    class(fyajl_parser), intent(inout) :: this
    character, intent(in) :: buffer(:)
    type(fyajl_status), intent(out) :: stat
    call parse_input(this, size(buffer, kind=int64), buffer, stat)
  end subroutine

  ! Parse one buffer for either PARSE_STRING or PARSE_ARRAY. Retain scanner
  ! and grammar state across calls so tokens and containers can span buffers.
  ! Return the parser status in STAT. BYTES_CONSUMED gives the number of bytes
  ! consumed from this buffer. COMPLETE_PARSE signals the end of input.
  !
  ! Parser state   Meaning
  ! uninitialized  Initial state before INIT.
  ! active         Ready to scan input after INIT.
  ! completed      COMPLETE_PARSE finished successfully.
  ! failed         The parser recorded an error.
  ! canceled       A callback requested that parsing stop.

  subroutine parse_input(this, length, buffer, stat)

    class(fyajl_parser), intent(inout) :: this
    integer(int64), intent(in) :: length
    character, intent(in) :: buffer(length)
    type(fyajl_status), intent(out) :: stat

    integer(int64) :: i
    integer :: token, count, k
    logical :: consumed, stop_after_root, require_root_delimiter
    character :: byte
    character(excerpt_radius) :: following

    this%used = 0

    ! Require an active parser before scanning any input.
    select case (this%state)
    case (failed, canceled)
      stat = current_status(this)
      return
    case (uninitialized, completed)
      call fail(this, 'Initialize the parser before supplying input.', this%position)
      call capture_excerpt(this, '', .false.)
      stat = FYAJL_STATUS_ERROR
      return
    end select

    ! Guard both byte counters against overflow on extremely large inputs.
    if (length > huge(this%used)) then
      call fail(this, 'Input buffer exceeds the per-call byte limit.', this%position)
    else if (length > huge(this%position%byte) - this%position%byte) then
      call fail(this, 'Input exceeds the source position range.', this%position)
    end if

    if (length > 0) this%started = .true.  ! disable parser option changes

    ! As in YAJL, multiple documents take precedence over trailing garbage.
    stop_after_root = this%allow_trailing_garbage .and. .not. this%allow_multiple_documents
    require_root_delimiter = .not. (this%allow_trailing_garbage .or. this%allow_multiple_documents)

    ! Scan the buffer one byte at a time. Advance only when SCAN_BYTE
    ! consumes the byte, so a delimiter that completes a token can be
    ! scanned again. Pass each complete token to ACCEPT_TOKEN to check
    ! the grammar and dispatch any applicable callback. Stop at the end
    ! of the buffer, on an error, or when a callback cancels parsing.
    ! In trailing-garbage mode, stop as soon as the top-level value ends.

    do while (int(this%used, int64) < length .and. this%state == active)
      if (stop_after_root .and. this%root == root_end .and. this%depth == 0) exit
      i = int(this%used, int64) + 1
      byte = buffer(i)
      call this%lexer%scan_byte(byte, this%position, token, consumed, require_root_delimiter .or. this%depth > 0)
      if (consumed) then
        call remember_byte(this, byte)  ! update the circular history and source position
        this%used = this%used + 1
      end if
      if (this%lexer%message /= '') then
        call fail(this, this%lexer%message, this%lexer%error_at)
      else if (token /= no_token) then
        call accept_token(this, token)
      end if
    end do

    if (this%state /= active) then  ! prepare diagnostic context after an error or cancellation
      count = int(min(int(excerpt_radius, int64), length - this%used, huge(this%position%byte) - this%position%byte))
      i = int(this%used, int64)
      do k = 1, count
        following(k:k) = buffer(i+k)
      end do
      call capture_excerpt(this, following(:count), length - this%used > count)
    end if

    stat = current_status(this)

  end subroutine parse_input

  integer function bytes_consumed(this)
    class(fyajl_parser), intent(in) :: this
    bytes_consumed = this%used
  end function

  ! Signal end of input to SCAN_EOF and pass any final token to ACCEPT_TOKEN.
  ! Normally at least one top-level value must be accepted and all containers
  ! must be closed. Partial-document mode relaxes these checks.
  ! For a completed, failed, or canceled parser, return its existing status.

  subroutine complete_parse(this, stat)

    class(fyajl_parser), intent(inout) :: this
    type(fyajl_status), intent(out) :: stat

    integer :: token

    select case (this%state)
    case (active)
      call this%lexer%scan_eof(this%position, token, this%allow_partial_document)
      if (this%lexer%message /= '') then
        call fail(this, this%lexer%message, this%lexer%error_at)
      else if (token /= no_token) then
        call accept_token(this, token)
      end if
      if (this%state == active) then
        if (.not. this%allow_partial_document .and. this%depth /= 0) then
          call fail(this, 'Unexpected end of input. ' // expected_input(this%stack(this%depth)), this%position)
        else if (.not. this%allow_partial_document .and. this%root == root_value) then
          call fail(this, 'Unexpected end of input. Expected a JSON value.', this%position)
        else
          this%state = completed
        end if
      end if
      if (this%state /= completed) call capture_excerpt(this, '', .false.)
    case (uninitialized)
      call fail(this, 'Initialize the parser before completing it.', this%position)
      call capture_excerpt(this, '', .false.)
    end select

    stat = current_status(this)

  end subroutine complete_parse

  ! Map parser states to public status codes and provide comparisons and
  ! short descriptions for those codes. Both active and completed map to
  ! FYAJL_STATUS_OK. FYAJL_GET_ERROR provides the input-specific diagnostic.

  type(fyajl_status) function current_status(this) result(stat)
    class(fyajl_parser), intent(in) :: this
    select case (this%state)
    case (active, completed)
      stat = FYAJL_STATUS_OK
    case (canceled)
      stat = FYAJL_STATUS_CLIENT_CANCELED
    case default
      stat = FYAJL_STATUS_ERROR
    end select
  end function

  pure logical function status_eq(this, other)
    class(fyajl_status), intent(in) :: this
    type(fyajl_status), intent(in) :: other
    status_eq = this%value == other%value
  end function

  pure logical function status_ne(this, other)
    class(fyajl_status), intent(in) :: this
    type(fyajl_status), intent(in) :: other
    status_ne = .not. status_eq(this, other)
  end function

  function fyajl_status_to_string(code) result(string)
    type(fyajl_status), intent(in) :: code
    character(:), allocatable :: string
    select case (code%value)
    case (FYAJL_STATUS_OK%value)
      string = 'ok'
    case (FYAJL_STATUS_CLIENT_CANCELED%value)
      string = 'client canceled parsing'
    case (FYAJL_STATUS_ERROR%value)
      string = 'parse error'
    case default
      string = 'unknown status'
    end select
  end function

  ! Check a complete scanner token against the top stack frame, or the root
  ! state at depth zero. Advance the enclosing state before pushing a new
  ! container frame.
  !
  ! State          Expected input
  ! root_value     Top-level value.
  ! root_end       End of input, or another value in multiple-document mode.
  ! object_first   String key or "}" for an empty object.
  ! object_key     String key after a comma.
  ! object_colon   ":" after a key.
  ! object_value   Value after a colon.
  ! object_next    "," or "}" after a value.
  ! array_first    Value or "]" for an empty array.
  ! array_value    Value after a comma.
  ! array_next     "," or "]" after a value.
  !
  ! The trailing-comma option also allows "}" in object_key and "]" in array_value.
  !
  ! Commas and colons advance the grammar without a callback. Dispatch the
  ! remaining accepted tokens, marking strings in key position as object keys.
  ! DISPATCH can fail on numeric conversion or stop on callback cancellation.

  subroutine accept_token(this, token)

    class(fyajl_parser), intent(inout) :: this
    integer, intent(in) :: token

    integer :: expected
    logical :: key

    expected = this%root
    if (this%depth > 0) expected = this%stack(this%depth)
    if (expected == root_end .and. this%allow_multiple_documents) expected = root_value
    key = .false.

    select case (token)
    case (colon)
      if (expected == object_colon) then
        this%stack(this%depth) = object_value
        return
      end if
      call unexpected_token(this, expected)
      return

    case (comma)
      select case (expected)
      case (object_next)
        this%stack(this%depth) = object_key
      case (array_next)
        this%stack(this%depth) = array_value
      case default
        call unexpected_token(this, expected)
      end select
      return

    case (map_close)
      if (expected == object_first .or. expected == object_next .or. &
          (expected == object_key .and. this%allow_trailing_commas)) then
        this%depth = this%depth - 1
      else
        call unexpected_token(this, expected)
      end if

    case (array_close)
      if (expected == array_first .or. expected == array_next .or. &
          (expected == array_value .and. this%allow_trailing_commas)) then
        this%depth = this%depth - 1
      else
        call unexpected_token(this, expected)
      end if

    case default
      key = token == string_token .and. (expected == object_first .or. expected == object_key)
      if (key) then
        this%stack(this%depth) = object_colon
      else
        select case (expected)
        case (root_value)
          this%root = root_end
        case (object_value)
          this%stack(this%depth) = object_next
        case (array_first, array_value)
          this%stack(this%depth) = array_next
        case default
          call unexpected_token(this, expected)
        end select
        if (this%state /= active) return
        if (token == map_open) call push_frame(this, object_first)
        if (token == array_open) call push_frame(this, array_first)
      end if
    end select

    if (this%state == active) call dispatch(this, token, key)

  end subroutine accept_token

  ! Push the initial grammar state for a newly opened array or object.
  ! Grow the stack as needed up to depth_limit. A depth or allocation error
  ! is reported at the opening token, before the stack depth changes.
  ! ACCEPT_TOKEN pops a frame by decrementing depth when a container closes,
  ! leaving the allocated stack available for reuse.

  subroutine push_frame(this, frame)

    class(fyajl_parser), intent(inout) :: this
    integer, intent(in) :: frame
    integer, allocatable :: stack(:)
    integer :: capacity, ios

    if (this%depth == depth_limit) then
      call fail(this, 'JSON nesting depth exceeds the parser limit.', this%lexer%token_start)
      return
    end if

    capacity = 0
    if (allocated(this%stack)) capacity = size(this%stack)
    if (this%depth == capacity) then
      allocate(stack(min(depth_limit, max(16, 2*capacity))), stat=ios)
      if (ios /= 0) then
        call fail(this, 'Unable to allocate JSON nesting storage.', this%lexer%token_start)
        return
      end if
      if (this%depth > 0) stack(:this%depth) = this%stack(:this%depth)
      call move_alloc(stack, this%stack)
    end if

    this%depth = this%depth + 1
    this%stack(this%depth) = frame

  end subroutine push_frame

  ! Invoke the callback for a token accepted by ACCEPT_TOKEN. The key flag
  ! selects the object-key callback for a string. Convert number text to an
  ! integer or real according to the final number state before invoking its
  ! callback. Report conversion errors and callback cancellation at the token start.

  subroutine dispatch(this, token, key)

    class(fyajl_parser), intent(inout) :: this
    integer, intent(in) :: token
    logical, intent(in) :: key

    integer :: code, ios
    integer(FYAJL_INTEGER_KIND) :: integer_value
    real(FYAJL_REAL_KIND) :: real_value

    select case (token)
    case (map_open)
      code = this%callbacks%start_map()
    case (map_close)
      code = this%callbacks%end_map()
    case (array_open)
      code = this%callbacks%start_array()
    case (array_close)
      code = this%callbacks%end_array()
    case (null_token)
      code = this%callbacks%null_value()
    case (true_token, false_token)
      code = this%callbacks%logical_value(token == true_token)
    case (string_token)
      if (key) then
        code = this%callbacks%map_key(this%lexer%text(:this%lexer%length))
      else
        code = this%callbacks%string_value(this%lexer%text(:this%lexer%length))
      end if
    case (number_token)
      if (this%lexer%number_state == number_zero .or. this%lexer%number_state == number_whole) then
        read(this%lexer%text(:this%lexer%length), *, iostat=ios) integer_value
        if (ios /= 0) then
          call fail(this, 'JSON integer is outside the signed 64-bit range.', this%lexer%token_start)
          return
        end if
        code = this%callbacks%integer_value(integer_value)
      else
        call convert_real(this%lexer%text(:this%lexer%length), real_value, ios)
        if (ios /= 0) then
          call fail(this, 'JSON real is outside the supported range or cannot be converted.', this%lexer%token_start)
          return
        end if
        code = this%callbacks%double_value(real_value)
      end if
    case default
      return
    end select

    if (code == FYAJL_TERMINATE_PARSING) then
      this%state = canceled
      this%message = 'Client canceled parsing.'
      this%error_at = this%lexer%token_start
    end if

  end subroutine dispatch

  ! Convert a syntax-checked number token with an internal READ. Mask the
  ! supported overflow, underflow, and inexact traps during conversion so the
  ! parser can handle failures. Return a nonzero ios if the READ fails or the
  ! result is nonfinite. Restore the caller's IEEE modes and flags before
  ! returning to DISPATCH.

  subroutine convert_real(text, value, ios)

    use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
    use, intrinsic :: ieee_exceptions, only: ieee_status_type, ieee_get_status, ieee_set_status, &
        ieee_support_halting, ieee_set_halting_mode, ieee_overflow, ieee_underflow, ieee_inexact

    character(*), intent(in) :: text
    real(FYAJL_REAL_KIND), intent(out) :: value
    integer, intent(out) :: ios

    type(ieee_status_type) :: saved

    call ieee_get_status(saved)
    if (ieee_support_halting(ieee_overflow)) call ieee_set_halting_mode(ieee_overflow, .false.)
    if (ieee_support_halting(ieee_underflow)) call ieee_set_halting_mode(ieee_underflow, .false.)
    if (ieee_support_halting(ieee_inexact)) call ieee_set_halting_mode(ieee_inexact, .false.)
    read(text, *, iostat=ios) value
    if (ios == 0) then
      if (.not. ieee_is_finite(value)) ios = 1
    end if
    call ieee_set_status(saved)

  end subroutine convert_real

  ! UNEXPECTED_TOKEN uses EXPECTED_INPUT to describe what the grammar
  ! expected and reports the error at the start of the offending token.
  ! FAIL records the failed state, message, and source position.
  ! CAPTURE_EXCERPT later uses that position to prepare the caret display.

  subroutine unexpected_token(this, expected)
    class(fyajl_parser), intent(inout) :: this
    integer, intent(in) :: expected
    call fail(this, expected_input(expected), this%lexer%token_start)
  end subroutine

  function expected_input(expected) result(message)
    integer, intent(in) :: expected
    character(64) :: message
    select case (expected)
    case (root_end)
      message = 'Unexpected input after the top-level JSON value.'
    case (object_first)
      message = 'Expected an object key or "}".'
    case (object_key)
      message = 'Expected an object key after ",".'
    case (object_colon)
      message = 'Expected ":" after the object key.'
    case (object_next)
      message = 'Expected "," or "}" after the object value.'
    case (array_first)
      message = 'Expected an array value or "]".'
    case (array_next)
      message = 'Expected "," or "]" after the array value.'
    case default
      message = 'Expected a JSON value.'
    end select
  end function expected_input

  subroutine fail(this, message, position)
    class(fyajl_parser), intent(inout) :: this
    character(*), intent(in) :: message
    type(source_position), intent(in) :: position
    this%state = failed
    this%message = message
    this%error_at = position
  end subroutine

  ! The circular history retains the last HISTORY_SIZE consumed bytes across
  ! input buffers so error excerpts can include preceding context.
  ! HISTORY_SLOT maps an absolute byte position to a slot for both writing
  ! and reading. REMEMBER_BYTE overwrites the oldest byte when the history
  ! is full.

  pure integer function history_slot(offset)
    integer(int64), intent(in) :: offset
    history_slot = 1 + int(modulo(offset - 1, int(history_size, int64)))
  end function

  ! Store the consumed byte in the history slot for its current position,
  ! then update the byte offset, line, and byte column for the next input byte.
  ! Remember whether the byte was a CR so a following LF counts as part of
  ! the same line break even across input buffers.

  subroutine remember_byte(this, byte)

    class(fyajl_parser), intent(inout) :: this
    character, intent(in) :: byte

    this%history(history_slot(this%position%byte)) = byte
    this%position%byte = this%position%byte + 1
    select case (byte)
    case (cr)
      this%position%line = this%position%line + 1
      this%position%column = 1
    case (lf)
      if (.not. this%previous_cr) this%position%line = this%position%line + 1
      this%position%column = 1
    case default
      this%position%column = this%position%column + 1
    end select
    this%previous_cr = byte == cr

  end subroutine remember_byte

  ! Retrieve a byte by its absolute input position. Positions before the
  ! next input byte refer to the circular history. The next byte and any
  ! later bytes come from FOLLOWING, the unconsumed input for the excerpt.
  ! The requested position must be within the retained history or FOLLOWING.

  pure character function source_byte(this, offset, following)
    class(fyajl_parser), intent(in) :: this
    integer(int64), intent(in) :: offset
    character(*), intent(in) :: following
    integer :: i
    if (offset < this%position%byte) then
      source_byte = this%history(history_slot(offset))
    else
      i = int(offset - this%position%byte) + 1
      source_byte = following(i:i)
    end if
  end function

  ! Build a bounded excerpt around the recorded error position. For errors
  ! reported at a token's start, the caret marks its first byte as long as
  ! that byte is still in the history. If the recorded position predates
  ! the retained history, move it to the current input position.
  !
  ! Read context from the circular history and the unconsumed input in
  ! FOLLOWING. Stop at line breaks and mark omitted context with ellipses.
  ! Compute the caret offset in the rendered excerpt, accounting for
  ! escaped control bytes.

  subroutine capture_excerpt(this, following, more)

    class(fyajl_parser), intent(inout) :: this
    character(*), intent(in) :: following
    logical, intent(in) :: more

    integer(int64) :: oldest, available_end, left, right, i
    integer :: n
    logical :: truncate_right
    character :: byte
    character(4) :: rendered

    oldest = max(1_int64, this%position%byte - history_size)
    available_end = this%position%byte + len(following)
    if (this%error_at%byte < oldest) this%error_at = this%position

    left = this%error_at%byte
    do while (left > oldest .and. this%error_at%byte - left < excerpt_radius)
      if (is_newline(source_byte(this, left - 1, following))) exit
      left = left - 1
    end do

    right = this%error_at%byte
    do while (right < available_end .and. right - this%error_at%byte < excerpt_radius)
      if (is_newline(source_byte(this, right, following))) exit
      right = right + 1
    end do

    truncate_right = more
    if (right < available_end) truncate_right = .not. is_newline(source_byte(this, right, following))

    this%excerpt_length = 0
    if (this%error_at%byte - left < this%error_at%column - 1) then
      this%excerpt(:3) = '...'
      this%excerpt_length = 3
    end if

    this%caret_offset = this%excerpt_length
    do i = left, right - 1
      byte = source_byte(this, i, following)
      n = 1
      if (byte == tab) then
        rendered = backslash // 't'
        n = 2
      else if (iachar(byte) < 32 .or. iachar(byte) == 127) then
        write(rendered, '(2a,z2.2)') backslash, 'x', iachar(byte)
        n = 4
      else
        rendered = byte
      end if
      this%excerpt(this%excerpt_length+1:this%excerpt_length+n) = rendered(:n)
      this%excerpt_length = this%excerpt_length + n
      if (i < this%error_at%byte) this%caret_offset = this%caret_offset + n
    end do

    if (truncate_right) then
      this%excerpt(this%excerpt_length+1:this%excerpt_length+3) = '...'
      this%excerpt_length = this%excerpt_length + 3
    end if

  end subroutine capture_excerpt

  ! Return the recorded error or cancellation message, or an empty string
  ! if there is no message. By default, include the input location, saved
  ! excerpt, and caret. Set VERBOSE to .false. to return only the message.

  function fyajl_get_error(this, verbose, buffer) result(string)

    class(fyajl_parser), intent(in) :: this
    logical, intent(in), optional :: verbose
    ! The parser retains source context. This argument is accepted for old callers.
    character, intent(in), optional :: buffer(:)

    character(:), allocatable :: string
    character(96) :: location

    string = trim(this%message)
    if (string == '') return
    if (present(verbose)) then
      if (.not. verbose) return
    end if
    write(location, '(" (line ",i0,", byte column ",i0,", byte ",i0,")")') &
        this%error_at%line, this%error_at%column, this%error_at%byte
    string = string // trim(location) // lf // this%excerpt(:this%excerpt_length) // lf // &
        repeat(' ', this%caret_offset) // '^'

  end function fyajl_get_error

  ! Scan one input byte at POSITION. The scanner state lets a token or
  ! comment span input buffers. Return NO_TOKEN when this byte does not
  ! complete a token. CONSUMED tells PARSE_INPUT whether to advance.
  !
  ! State                 Meaning
  ! between_tokens        Skip whitespace, check for comments, or call START_TOKEN.
  ! after_slash           Expect "/" or "*" to choose the comment kind.
  ! line_comment          Consume comment text up to a line break.
  ! block_comment         Consume comment text and look for "*".
  ! block_star            A "*" was seen in a block comment. "/" closes it.
  ! in_string             Read quoted text with SCAN_STRING.
  ! in_escape             Read the byte after a backslash with SCAN_STRING.
  ! in_unicode            Read four hex digits with SCAN_UNICODE.
  ! expect_low_backslash  Expect a backslash to start the low-surrogate escape.
  ! expect_low_u          Expect "u" after the low-surrogate backslash.
  ! in_number             Scan number text with SCAN_NUMBER.
  ! in_literal            Match null, true, or false and check for a delimiter.
  !
  ! Within in_number, number_state tracks the syntax of the number.
  !
  ! A string token consumes its closing quote. A number or literal can
  ! emit a token with CONSUMED false so the parser can scan the delimiter
  ! again. If REQUIRE_DELIMITER is false, emit a matched literal immediately
  ! and let a complete number end at any byte that cannot extend it. This
  ! applies at the root in multiple-document and trailing-garbage modes.
  ! SCAN_EOF handles a pending token at end of input. On error,
  ! MESSAGE and ERROR_AT describe the failure and CONSUMED is false.

  subroutine scan_byte(this, byte, position, token, consumed, require_delimiter)

    class(scanner), intent(inout) :: this
    character, intent(in) :: byte
    type(source_position), intent(in) :: position
    integer, intent(out) :: token
    logical, intent(out) :: consumed
    logical, intent(in) :: require_delimiter

    token = no_token
    consumed = .true.

    select case (this%state)
    case (between_tokens)
      select case (byte)
      case (' ', tab, lf, cr)
        if (is_newline(byte)) this%newline_pending = .true.
        return
      case ('/')
        if (this%allow_comments) then
          this%state = after_slash
          return
        end if
      case ('!')
        if (this%allow_bang_comments) then
          this%state = line_comment
          return
        end if
      end select
      call this%start_token(byte, position, token)

    case (after_slash)
      select case (byte)
      case ('/')
        this%state = line_comment
      case ('*')
        this%state = block_comment
      case default
        this%message = 'Expected "/" or "*" after "/" to start a comment.'
        this%error_at = position
      end select

    case (line_comment)
      if (is_newline(byte)) then
        this%newline_pending = .true.
        this%state = between_tokens
      end if

    case (block_comment, block_star)
      if (is_newline(byte)) this%newline_pending = .true.
      if (this%state == block_star .and. byte == '/') then
        this%state = between_tokens
      else if (byte == '*') then
        this%state = block_star
      else
        this%state = block_comment
      end if

    case (in_string, in_escape)
      call this%scan_string(byte, position, token)

    case (in_unicode, expect_low_backslash, expect_low_u)
      call this%scan_unicode(byte, position)

    case (in_number)
      if (this%is_delimiter(byte)) then
        consumed = .false.
        call this%finish_number(position, token)
      else if (.not. require_delimiter) then
        call this%scan_number(byte, position, token)
        consumed = token == no_token
      else
        call this%scan_number(byte, position)
      end if

    case (in_literal)
      if (this%literal_matched == this%literal_length) then
        consumed = .false.
        if (this%is_delimiter(byte)) then
          token = this%literal_token
          this%state = between_tokens
        else
          this%message = 'Expected a delimiter after the JSON literal.'
          this%error_at = position
        end if
      else if (byte == this%literal(this%literal_matched+1:this%literal_matched+1)) then
        this%literal_matched = this%literal_matched + 1
        if (.not. require_delimiter .and. this%literal_matched == this%literal_length) then
          token = this%literal_token
          this%state = between_tokens
        end if
      else
        this%message = 'Invalid JSON literal. Expected "' // trim(this%literal) // '".'
        this%error_at = this%token_start
      end if
    end select

    if (this%message /= '') consumed = .false.

  end subroutine scan_byte


  subroutine start_token(this, byte, position, token)

    class(scanner), intent(inout) :: this
    character, intent(in) :: byte
    type(source_position), intent(in) :: position
    integer, intent(out) :: token

    this%token_start = position
    this%token_after_newline = this%newline_pending
    this%newline_pending = .false.
    token = no_token
    select case (byte)
    case ('{')
      token = map_open
    case ('}')
      token = map_close
    case ('[')
      token = array_open
    case (']')
      token = array_close
    case (':')
      token = colon
    case (',')
      token = comma
    case ('"')
      this%state = in_string
      this%length = 0
      this%utf8_remaining = 0
      this%high_surrogate = 0
      if (.not. allocated(this%text)) call this%grow_text(position)
    case ('n', 't', 'f')
      this%state = in_literal
      select case (byte)
      case ('n')
        this%literal = 'null'
        this%literal_length = 4
        this%literal_token = null_token
      case ('t')
        this%literal = 'true'
        this%literal_length = 4
        this%literal_token = true_token
      case ('f')
        this%literal = 'false'
        this%literal_length = 5
        this%literal_token = false_token
      end select
      this%literal_matched = 1
    case ('-', '0':'9', '.')
      this%state = in_number
      this%number_state = number_start
      this%length = 0
      call this%scan_number(byte, position)
    case default
      this%message = 'Unexpected byte in JSON input.'
      this%error_at = position
    end select

  end subroutine start_token

  ! Scan one byte of a quoted string, decoding ordinary escapes into the
  ! token buffer. Validate literal UTF-8 bytes and start a Unicode escape
  ! when a backslash is followed by "u". Emit a token at the closing quote.
  ! SCAN_BYTE calls this in state in_string or in_escape. In the latter state,
  ! the current byte follows a backslash.

  subroutine scan_string(this, byte, position, token)

    class(scanner), intent(inout) :: this
    character, intent(in) :: byte
    type(source_position), intent(in) :: position
    integer, intent(out) :: token

    character :: decoded

    token = no_token
    if (this%state == in_string) then
      if (this%validate_utf8 .and. (this%utf8_remaining > 0 .or. iachar(byte) >= 128)) then
        call this%scan_utf8(byte, position)
        return
      end if
      select case (byte)
      case ('"')
        token = string_token
        this%state = between_tokens
      case (backslash)
        this%state = in_escape
      case default
        if (iachar(byte) < 32) then
          this%message = 'Unescaped control byte in JSON string.'
          this%error_at = position
        else
          call this%append_byte(byte, position)
        end if
      end select
    else
      select case (byte)
      case ('"', backslash, '/')
        decoded = byte
      case ('b')
        decoded = achar(8)
      case ('f')
        decoded = achar(12)
      case ('n')
        decoded = lf
      case ('r')
        decoded = cr
      case ('t')
        decoded = tab
      case ('u')
        this%unicode_unit = 0
        this%unicode_digits = 0
        this%state = in_unicode
        return
      case default
        this%message = 'Invalid escape in JSON string.'
      end select

      if (this%message == '') then
        call this%append_byte(decoded, position)
        this%state = in_string
      else
        this%error_at = position
      end if
    end if

  end subroutine scan_string

  ! Accumulate four hex digits per Unicode escape. A high surrogate
  ! requires a second escape with a low surrogate before emitting UTF-8.
  ! Keep the digits and any pending surrogate across input buffers.

  subroutine scan_unicode(this, byte, position)

    class(scanner), intent(inout) :: this
    character, intent(in) :: byte
    type(source_position), intent(in) :: position

    integer :: digit, codepoint

    select case (this%state)
    case (expect_low_backslash)
      if (byte == backslash) then
        this%state = expect_low_u
      else
        this%message = 'Expected a low surrogate after a high surrogate.'
        this%error_at = position
      end if
      return
    case (expect_low_u)
      if (byte == 'u') then
        this%unicode_unit = 0
        this%unicode_digits = 0
        this%state = in_unicode
      else
        this%message = 'Expected a low surrogate after a high surrogate.'
        this%error_at = position
      end if
      return
    end select

    select case (byte)
    case ('0':'9')
      digit = iachar(byte) - iachar('0')
    case ('A':'F')
      digit = iachar(byte) - iachar('A') + 10
    case ('a':'f')
      digit = iachar(byte) - iachar('a') + 10
    case default
      this%message = 'Expected a hexadecimal digit in a Unicode escape.'
      this%error_at = position
      return
    end select
    this%unicode_unit = 16*this%unicode_unit + digit
    this%unicode_digits = this%unicode_digits + 1
    if (this%unicode_digits < 4) return

    codepoint = this%unicode_unit
    if (this%high_surrogate /= 0) then
      if (codepoint < low_surrogate_first .or. codepoint > low_surrogate_last) then
        this%message = 'Expected a low surrogate after a high surrogate.'
        this%error_at = position
        return
      end if
      codepoint = 65536 + 1024*(this%high_surrogate - high_surrogate_first) + (codepoint - low_surrogate_first)
      this%high_surrogate = 0
    else if (codepoint >= high_surrogate_first .and. codepoint < low_surrogate_first) then
      this%high_surrogate = codepoint
      this%state = expect_low_backslash
      return
    else if (codepoint >= low_surrogate_first .and. codepoint <= low_surrogate_last) then
      this%message = 'Unexpected low surrogate in a Unicode escape.'
      this%error_at = position
      return
    end if

    call this%append_utf8(codepoint, position)
    this%state = in_string

  end subroutine scan_unicode

  ! Validate and append one literal UTF-8 byte. Restricted first continuation
  ! ranges reject overlong encodings, surrogates, and values above U+10FFFF.

  subroutine scan_utf8(this, byte, position)

    class(scanner), intent(inout) :: this
    character, intent(in) :: byte
    type(source_position), intent(in) :: position

    integer :: code

    code = iachar(byte)
    if (this%utf8_remaining > 0) then
      if (code < this%utf8_min .or. code > this%utf8_max) then
        this%message = 'Invalid UTF-8 continuation byte in JSON string.'
        this%error_at = position
        return
      end if
      this%utf8_remaining = this%utf8_remaining - 1
      this%utf8_min = 128
      this%utf8_max = 191
    else
      select case (code)
      case (194:223)
        this%utf8_remaining = 1
      case (224:239)
        this%utf8_remaining = 2
        if (code == 224) this%utf8_min = 160
        if (code == 237) this%utf8_max = 159
      case (240:244)
        this%utf8_remaining = 3
        if (code == 240) this%utf8_min = 144
        if (code == 244) this%utf8_max = 143
      case default
        this%message = 'Invalid UTF-8 leading byte in JSON string.'
        this%error_at = position
        return
      end select
    end if
    call this%append_byte(byte, position)

  end subroutine scan_utf8

  ! Encode a Unicode scalar value as UTF-8 and append it to the token buffer.

  subroutine append_utf8(this, codepoint, position)

    class(scanner), intent(inout) :: this
    integer, intent(in) :: codepoint
    type(source_position), intent(in) :: position

    character(4) :: bytes
    integer :: length, lead, remaining, i

    select case (codepoint)
    case (:127)
      length = 1
      lead = 0
    case (128:2047)
      length = 2
      lead = 192
    case (2048:65535)
      length = 3
      lead = 224
    case default
      length = 4
      lead = 240
    end select
    remaining = codepoint
    do i = length, 2, -1
      bytes(i:i) = char(128 + mod(remaining, 64))
      remaining = remaining / 64
    end do
    bytes(1:1) = char(lead + remaining)
    do i = 1, length
      call this%append_byte(bytes(i:i), position)
      if (this%message /= '') return
    end do

  end subroutine append_utf8

  ! Scan one byte of a number. START_TOKEN passes the first byte with state
  ! set to in_number and number_state set to number_start. A valid byte advances
  ! the number state and is appended to the token buffer. FINISH_NUMBER checks
  ! whether the token can end at a delimiter or at end of input.
  ! If TOKEN is present, also try to finish when the byte cannot extend the
  ! number. SCAN_BYTE uses this form when a root value needs no delimiter.

  subroutine scan_number(this, byte, position, token)

    class(scanner), intent(inout) :: this
    character, intent(in) :: byte
    type(source_position), intent(in) :: position
    integer, intent(out), optional :: token

    integer :: next_state
    logical :: digit

    if (present(token)) token = no_token
    next_state = 0
    digit = iachar(byte) >= iachar('0') .and. iachar(byte) <= iachar('9')
    select case (this%number_state)
    case (number_start, number_minus)
      if (byte == '-' .and. this%number_state == number_start) then
        next_state = number_minus
      else if (byte == '0') then
        next_state = number_zero
      else if (digit) then
        next_state = number_whole
      else if (byte == '.' .and. this%allow_leading_point) then
        next_state = number_dot
      end if
    case (number_zero, number_whole)
      if (digit .and. this%number_state == number_whole) then
        next_state = number_whole
      else if (byte == '.') then
        next_state = number_dot
      else if (byte == 'e' .or. byte == 'E') then
        next_state = number_e
      end if
    case (number_dot, number_fraction)
      if (digit) then
        next_state = number_fraction
      else if (this%number_state == number_fraction .and. (byte == 'e' .or. byte == 'E')) then
        next_state = number_e
      end if
    case (number_e, number_esign, number_exponent)
      if (digit) then
        next_state = number_exponent
      else if (this%number_state == number_e .and. (byte == '+' .or. byte == '-')) then
        next_state = number_esign
      end if
    end select

    if (next_state /= 0) then
      this%number_state = next_state
      call this%append_byte(byte, position)
    else if (present(token)) then
      call this%finish_number(position, token)
    else
      this%message = 'Invalid JSON number.'
      this%error_at = position
    end if

  end subroutine scan_number


  subroutine finish_number(this, position, token)

    class(scanner), intent(inout) :: this
    type(source_position), intent(in) :: position
    integer, intent(out) :: token

    token = no_token
    select case (this%number_state)
    case (number_zero, number_whole, number_fraction, number_exponent)
      token = number_token
      this%state = between_tokens
    case default
      this%message = 'Incomplete JSON number. Expected a digit.'
      this%error_at = position
    end select

  end subroutine finish_number

  ! Finish scanning when COMPLETE_PARSE signals end of input. Emit a pending
  ! number or literal if it is complete, and let EOF terminate a line comment.
  ! In partial-document mode, also allow EOF in a string or block comment.
  ! Report unfinished escapes, UTF-8 sequences, and other tokens at EOF.

  subroutine scan_eof(this, position, token, allow_partial_document)

    class(scanner), intent(inout) :: this
    type(source_position), intent(in) :: position
    integer, intent(out) :: token
    logical, intent(in) :: allow_partial_document

    token = no_token
    this%error_at = position
    select case (this%state)
    case (between_tokens, line_comment)
      this%state = between_tokens
    case (after_slash)
      this%message = 'Unexpected end of input. Expected "/" or "*" to start a comment.'
    case (block_comment, block_star)
      if (.not. allow_partial_document) then
        this%message = 'Unexpected end of input. Expected "*/" to close the block comment.'
      end if
    case (in_string)
      if (this%utf8_remaining > 0) then
        this%message = 'Unexpected end of input inside a UTF-8 sequence.'
      else if (.not. allow_partial_document) then
        this%message = 'Unexpected end of input. Expected a closing quote.'
      end if
    case (in_escape)
      this%message = 'Unexpected end of input inside a string escape.'
    case (in_unicode)
      this%message = 'Unexpected end of input inside a Unicode escape.'
    case (expect_low_backslash, expect_low_u)
      this%message = 'Unexpected end of input. Expected a low surrogate.'
    case (in_literal)
      if (this%literal_matched == this%literal_length) then
        token = this%literal_token
        this%state = between_tokens
      else
        this%message = 'Unexpected end of input. Expected JSON literal "' // trim(this%literal) // '".'
      end if
    case (in_number)
      call this%finish_number(position, token)
      if (token == no_token) this%message = 'Unexpected end of input in a JSON number. Expected a digit.'
    end select

  end subroutine scan_eof

  pure logical function is_delimiter(this, byte)
    class(scanner), intent(in) :: this
    character, intent(in) :: byte
    select case (byte)
    case (' ', tab, lf, cr, '{', '}', '[', ']', ',', ':')
      is_delimiter = .true.
    case ('/')
      is_delimiter = this%allow_comments
    case ('!')
      is_delimiter = this%allow_bang_comments
    case default
      is_delimiter = .false.
    end select
  end function

  ! Recognize individual CR and LF bytes. REMEMBER_BYTE uses previous_cr
  ! to count CR followed by LF as one line ending, even across input buffers.

  pure logical function is_newline(byte)
    character, intent(in) :: byte
    is_newline = (byte == lf .or. byte == cr)
  end function

  ! Append one byte to the current token's text. The caller supplies a decoded
  ! byte for a string or the original input byte for a number. If the buffer
  ! needs to grow, GROW_TEXT reports any error at the supplied source position.

  subroutine append_byte(this, byte, position)
    class(scanner), intent(inout) :: this
    character, intent(in) :: byte
    type(source_position), intent(in) :: position
    if (.not. allocated(this%text)) then
      call this%grow_text(position)
    else if (this%length == len(this%text)) then
      call this%grow_text(position)
    end if
    if (this%message /= '') return
    this%length = this%length + 1
    this%text(this%length:this%length) = byte
  end subroutine


  subroutine grow_text(this, position)

    class(scanner), intent(inout) :: this
    type(source_position), intent(in) :: position

    character(:), allocatable :: text
    integer :: capacity, ios

    if (this%length == token_limit) then
      this%message = 'JSON token exceeds the token size limit.'
      this%error_at = position
      return
    end if

    capacity = max(128, 2*this%length)
    allocate(character(min(token_limit, capacity)) :: text, stat=ios)
    if (ios /= 0) then
      this%message = 'Unable to allocate JSON token storage.'
      this%error_at = position
      return
    end if
    if (this%length > 0) text(:this%length) = this%text(:this%length)
    call move_alloc(text, this%text)

  end subroutine grow_text

end module yajl_fort
