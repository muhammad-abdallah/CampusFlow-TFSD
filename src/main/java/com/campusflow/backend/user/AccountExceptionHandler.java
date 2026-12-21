package com.campusflow.backend.user;
import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.*;
@RestControllerAdvice(assignableTypes={AuthController.class, UserController.class})
public class AccountExceptionHandler {
    @ExceptionHandler(AccountException.class)
    public ProblemDetail handle(AccountException e) { return ProblemDetail.forStatusAndDetail(e.status(), e.getMessage()); }
}
