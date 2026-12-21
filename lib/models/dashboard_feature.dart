import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';

/// Represents a dashboard feature tile shown on the home screen.
class DashboardFeature extends Equatable {
  const DashboardFeature({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.route,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;
  final String route;

  @override
  List<Object?> get props => [id, title, description, icon, route];
}
