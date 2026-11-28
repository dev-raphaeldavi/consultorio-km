import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

test('formulário de orçamento não cria ciclo de mutação no modal',async()=>{
  const source=await readFile(new URL('../src/app.js',import.meta.url),'utf8');
  assert.doesNotMatch(source,/new MutationObserver\(syncBudgetBusinessModel\)/);
  assert.match(source,/modal\.addEventListener\('change'.*syncBudgetBusinessModel/s);
  assert.match(source,/odontogram-modal'\);syncBudgetBusinessModel\(\)/);
});
