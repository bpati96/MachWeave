program compact6_periodic_test
  use, intrinsic :: iso_fortran_env, only : real64, error_unit
  implicit none

  integer, parameter :: rk = real64
  integer, parameter :: nlevels = 4
  integer, parameter :: sizes(nlevels) = [32, 64, 128, 256]
  real(rk), parameter :: pi = acos(-1.0_rk)
  real(rk) :: previous_l2, observed_order
  real(rk) :: l2_error, linf_error
  integer :: level

  previous_l2 = 0.0_rk
  write(*,'(a)') ' n          L2 error        Linf error      observed order'

  do level = 1, nlevels
    call evaluate_error(sizes(level), l2_error, linf_error)

    if (level == 1) then
      write(*,'(i4,2(2x,es16.8),2x,a)') sizes(level), l2_error, linf_error, '-'
    else
      observed_order = log(previous_l2/l2_error)/log(2.0_rk)
      write(*,'(i4,3(2x,es16.8))') sizes(level), l2_error, linf_error, observed_order
    end if

    previous_l2 = l2_error
  end do

  if (observed_order < 5.8_rk) then
    write(error_unit,'(a,f8.4)') 'FAIL: compact derivative observed order = ', observed_order
    error stop 1
  end if

  write(*,'(a)') 'PASS: periodic compact derivative demonstrates sixth-order convergence.'

contains

  subroutine evaluate_error(n, l2_error, linf_error)
    integer, intent(in) :: n
    real(rk), intent(out) :: l2_error, linf_error
    real(rk), allocatable :: values(:), derivative(:), exact(:)
    real(rk) :: h, x
    integer :: i

    allocate(values(n), derivative(n), exact(n))
    h = 2.0_rk*pi/real(n, rk)

    do i = 1, n
      x = real(i-1, rk)*h
      values(i) = sin(2.0_rk*x) + 0.25_rk*cos(5.0_rk*x)
      exact(i) = 2.0_rk*cos(2.0_rk*x) - 1.25_rk*sin(5.0_rk*x)
    end do

    call compact_first_derivative_periodic(values, h, derivative)
    l2_error = sqrt(sum((derivative-exact)**2)/real(n, rk))
    linf_error = maxval(abs(derivative-exact))
  end subroutine evaluate_error

  subroutine compact_first_derivative_periodic(values, spacing, derivative)
    real(rk), intent(in) :: values(:)
    real(rk), intent(in) :: spacing
    real(rk), intent(out) :: derivative(size(values))
    real(rk), parameter :: alpha = 1.0_rk/3.0_rk
    real(rk), parameter :: coeff_near = 14.0_rk/9.0_rk
    real(rk), parameter :: coeff_far = 1.0_rk/9.0_rk
    real(rk), allocatable :: rhs(:)
    integer :: i, n
    integer :: im1, im2, ip1, ip2

    n = size(values)
    if (n < 5) error stop 'compact derivative requires at least five points'
    if (spacing <= 0.0_rk) error stop 'compact derivative spacing must be positive'

    allocate(rhs(n))
    do i = 1, n
      im1 = modulo(i-2, n) + 1
      im2 = modulo(i-3, n) + 1
      ip1 = modulo(i,   n) + 1
      ip2 = modulo(i+1, n) + 1

      rhs(i) = coeff_near*(values(ip1)-values(im1))/(2.0_rk*spacing) &
             + coeff_far *(values(ip2)-values(im2))/(4.0_rk*spacing)
    end do

    call solve_symmetric_cyclic_tridiagonal(alpha, rhs, derivative)
  end subroutine compact_first_derivative_periodic

  subroutine solve_symmetric_cyclic_tridiagonal(off_diagonal, rhs, solution)
    real(rk), intent(in) :: off_diagonal
    real(rk), intent(in) :: rhs(:)
    real(rk), intent(out) :: solution(size(rhs))
    real(rk), allocatable :: lower(:), diagonal(:), upper(:), work(:), correction(:)
    real(rk) :: gamma, factor
    integer :: n

    n = size(rhs)
    allocate(lower(n), diagonal(n), upper(n), work(n), correction(n))

    lower = off_diagonal
    diagonal = 1.0_rk
    upper = off_diagonal

    gamma = -diagonal(1)
    diagonal(1) = diagonal(1) - gamma
    diagonal(n) = diagonal(n) - off_diagonal*off_diagonal/gamma

    call solve_tridiagonal(lower, diagonal, upper, rhs, work)

    correction = 0.0_rk
    correction(1) = gamma
    correction(n) = off_diagonal
    call solve_tridiagonal(lower, diagonal, upper, correction, solution)

    factor = (work(1) + off_diagonal*work(n)/gamma) &
           / (1.0_rk + solution(1) + off_diagonal*solution(n)/gamma)
    solution = work - factor*solution
  end subroutine solve_symmetric_cyclic_tridiagonal

  subroutine solve_tridiagonal(lower, diagonal, upper, rhs, solution)
    real(rk), intent(in) :: lower(:), diagonal(:), upper(:), rhs(:)
    real(rk), intent(out) :: solution(size(rhs))
    real(rk), allocatable :: modified_upper(:), modified_rhs(:)
    real(rk) :: denominator
    integer :: i, n

    n = size(rhs)
    allocate(modified_upper(n), modified_rhs(n))

    modified_upper(1) = upper(1)/diagonal(1)
    modified_rhs(1) = rhs(1)/diagonal(1)

    do i = 2, n
      denominator = diagonal(i) - lower(i)*modified_upper(i-1)
      if (abs(denominator) <= epsilon(denominator)) then
        error stop 'singular tridiagonal system'
      end if
      if (i < n) modified_upper(i) = upper(i)/denominator
      modified_rhs(i) = (rhs(i)-lower(i)*modified_rhs(i-1))/denominator
    end do

    solution(n) = modified_rhs(n)
    do i = n-1, 1, -1
      solution(i) = modified_rhs(i)-modified_upper(i)*solution(i+1)
    end do
  end subroutine solve_tridiagonal

end program compact6_periodic_test
