import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

String friendlyErrorMessage(Object error) {
  if (error is AuthException) {
    switch (error.code) {
      case 'invalid_credentials':
        return 'Email or password is incorrect.';
      case 'email_not_confirmed':
        return 'Please verify your email before signing in.';
      case 'user_already_exists':
        return 'An account with this email already exists.';
      case 'weak_password':
        return 'Choose a stronger password.';
      default:
        return 'We could not complete the account request. Check your details and try again.';
    }
  }
  if (error is PostgrestException) {
    switch (error.code) {
      case '23505':
        return 'That record already exists. Check the details and try again.';
      case '23503':
        return 'This record is linked to other information and cannot be changed yet.';
      case '42501':
        return 'You do not have permission to perform this action.';
      case '23514':
      case '22P02':
        return 'Some of the information is invalid. Check the fields and try again.';
      case 'PGRST116':
        return 'The requested record could not be found.';
      default:
        return 'We could not save your changes. Check the information and try again.';
    }
  }
  if (error is SocketException || error is TimeoutException) {
    return 'Connection problem. Check your internet and try again.';
  }
  if (error is FormatException || error is ArgumentError) {
    return 'Some of the information is invalid. Check the fields and try again.';
  }
  if (error is UnsupportedError) {
    return error.message.toString();
  }
  if (error is StateError) {
    return error.message;
  }
  return 'Something went wrong. Please try again.';
}
