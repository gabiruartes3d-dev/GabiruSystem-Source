import 'package:flutter/material.dart';

enum FieldKind { text, multiline, number, boolean, date, select, json }

class FieldSpec {
  const FieldSpec(
    this.key,
    this.label, {
    this.kind = FieldKind.text,
    this.required = false,
    this.options = const {},
    this.defaultValue,
    this.helper,
  });

  final String key;
  final String label;
  final FieldKind kind;
  final bool required;
  final Map<String, String> options;
  final Object? defaultValue;
  final String? helper;
}

class EntityConfig {
  const EntityConfig({
    required this.entity,
    required this.title,
    required this.singular,
    required this.icon,
    required this.fields,
    required this.displayFields,
    this.primaryField = 'name',
    this.readOnly = false,
    this.description,
    this.defaultSort = '-created_date',
  });

  final String entity;
  final String title;
  final String singular;
  final IconData icon;
  final List<FieldSpec> fields;
  final List<String> displayFields;
  final String primaryField;
  final bool readOnly;
  final String? description;
  final String defaultSort;
}
