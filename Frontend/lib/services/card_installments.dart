/// Referência inicial de venda parcelada no cartão.
///
/// A taxa de 1x já considera o custo do crédito para o lojista; cada parcela
/// adicional acrescenta 1,99 p.p. O administrador pode ajustar o preço final
/// do orçamento livremente, e a tabela deixa o encargo explícito ao cliente.
double cardInstallmentRate(int installments) {
  final count = installments.clamp(1, 12);
  return 3.99 + (count - 1) * 1.99;
}

double cardInstallmentTotal(double amount, int installments) =>
    amount * (1 + cardInstallmentRate(installments) / 100);

double cardInstallmentValue(double amount, int installments) =>
    cardInstallmentTotal(amount, installments) / installments;
