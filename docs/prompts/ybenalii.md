# Prompt journal, ybenalii

Prompts as sent, in the language they were written in, chronological order.
Method and rules are in [README.md](README.md).

## #33, enclave identity behind the identity interface

> je veux que l'identite logicielle ne soit choisie qu'a la compilation et jamais pendant l'execution
> un reglage ou un repli au runtime permettrait a un attaquant de forcer des cles lisibles au lieu de la secure enclave
> propose une constante qui combine kDebugMode et un define explicite pour qu'elle vaille toujours false en release
> verifie qu'aucun chemin de createAppIdentity ne retombe sur des cles logicielles quand l'enclave est absente
> je veux prouver que l'id est identique sur les deux chemins
> construis la meme identite avec fromSeeds puis avec fromExternalSigner et un signataire de digest de test
> compare l'id et les deux cles publiques et la carte de contact
> verifie aussi qu'une signature du chemin externe se valide avec la cle publique du chemin logiciel
> j veux faire en sorte de placer chaque nouveau test dans un nouveau fichier pour ne pas entrer en conflit avec mon autre branche qui modifie identity test
> donne moi la verification complete a lancer avant le push avec le resultat attendu

## Fix #92, a blob belongs to the connection that published it
> avec une nouvelle connexion, ça recree un blob ou pas ?

> Tu proposes quoi pour ne pas perdre le blob pour chaque id apres qu'une connexion se perde

> quels fichiers modifier

> faisons le fix [texte de l'issue 92 colle]
> Ecris [registry_test.go et main_test.go] :
- couvre [Publish, Fetch, RemoveConn, la limite de 64, ValidID, et le bug : la 1re connexion se ferme, le blob de la 2e reste] ;
- main_test.go via net.Pipe, sans réseau : [refus avant AUTH, commande inconnue, ligne trop longue] ;
- reutilise les helpers d'identity_test.go sans les modifier 
- verifie l'erreur exacte, mets un delai sur chaque lecture

## Refactor #94, aes gcm takes an explicit nonce and associated data
> Je te donne crypto.dart et address_blob.dart. Rends aesGcmSeal et aesGcmOpen dependants d'un nonce et de données associées obligatoires, avec un refus si le nonce ne fait pas 12 octets. Les appels de address_blob.dart passent les 12 zéros explicitement. Le format des blobs ne doit pas changer, aucune dépendance ajoutee, style du repo respecte. Rends chaque modif complete

> ecris client/test/crypto_test.dart : un aller-retour avec un nonce non nul et des données associées, l'ancien usage avec les zéros, lechec du tag si les données associées changent, et le refus d'un nonce de mauvaise taille pour seal et pour open. Donne un tableau test / case du ticket.


> Depuis client/, dart analyze --fatal-infos et dart test donnent la sortie ci-dessous explique la cause et la correction minimale stp

> verifie que aesGcmSeal et aesGcmOpen exigent un nonce et des données associees que la taille du nonce est controlee, que les appels de address_blob.dart passent les zeros explicitement et que crypto_test.dart couvre les 4 cases du ticket Signale tout ecart et tout risque de reuse de nonce que je n'aurais pas couvert

> ma primitive AES-GCM fait confiance a son appelant alors que le nonce et la cle viendront bientot du reseau via les trames de #36
> Une primitive qui recoit des donnees non fiables doit les valider elle-meme et echouer dans le type d'erreur du paquet
> confirme ou contredis cette lecture avant qu'on corrige quoi que ce soit

> je veux que crypto.dart applique trois invariants
> toute erreur du paquet est une RegistryException
> Aucune cle ni aucun nonce n'est utilise sans controle de taille
> le message d'erreur donne la taille attendue et la taille recue sans jamais exposer la valeur
> cherche un chemin d'appel qui violerait encore l'un de ces invariants apres ma correction
> les tests de seal et open sont symetriques donc ils ne peuvent pas detecter un changement fait des deux cotes a la fois
> seul un vecteur fige garantit que le format sur le reseau ne bouge pas
> je propose un blob genere par une implementation tierce avec des graines fixes puis verifie par une deuxieme implementation independante
> dis-moi si ce vecteur couvre vraiment le nonce et la derivation de cle et la signature et l'encodage des champs ou s'il me faut un vecteur par element
> le zero nonce reste sur pour lesblobs prce que chaque cle derive d'une paire ephemere neuve
> ce raisonnement ne tient pls pour une cle de session qui scelle beaucoup de trames
