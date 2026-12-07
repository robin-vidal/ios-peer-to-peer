# Prompt journal, ybenalii

Prompts as sent, in the language they were written in, chronological order.
Method and rules are in [README.md](README.md).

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

## Fix #93, refuse a hostile address blob field instead of crashing

> Je travaille sur le paquet Dart pur client/ (sans Flutter, Dart 3.14, lints recommended et strict-casts), et je dois traiter le ticket #93 que je te colle ci-dessous avec address_blob.dart, registry_client.dart, codec.dart et exceptions.dart ; RegistryException est une sealed class ; est-ce que tu peux lister chaque endroit ou une donnee venant d'un contact ou du serveur peut lever une erreur qui n'est pas une RegistryException, avec la ligne, la valeur qui declenche l'erreur et l'exception obtenue, y compris les cas que le ticket ne cite pas

> Avant d'ecrire du code, explique-moi pourquoi ces erreurs sont atteignables malgre la verification de signature : qui controle ces champs, a quel moment la signature est verifiee, et pourquoi un contact malveillant ou compromis peut quand meme envoyer ces valeurs

> Propose la correction en langage naturel pour chaque cas, sans code : ou placer le controle, quelle valeur limite utiliser et pourquoi, et quel message d'erreur, sans reveler de donnee sensible  precise ce qui ne change pas pour un client honnete

> Pour chaque cas que tu as trouve transforme l'erreur en ProtocolException en controlant la valeur avant de l'utiliser : la borne de DateTime.fromMillisecondsSinceEpoch verifiee avant l'appel, l'hote decode en UTF-8 strict avec un refus explicite et le base64 du challenge et du blob decode par une seule fonction qui refuse proprement je ne veux pas de try/catch large qui avalerait d'autres erreurs, et le format des blobs comme les messages d'erreur existants doivent rester identiques rends-moi les fichiers complets termines par un retour a la ligne avec un resume des changements

> J'ai besoin de tests qui fabriquent un blob correctement chiffre et signe par l'auteur attendu, mais avec une date hors des bornes de DateTime dans les deux sens, un hote en UTF-8 invalide, et un champ base64 malforme cote client ; chaque refus doit etre une ProtocolException, donc une RegistryException ; utilise expectLater pour les appels asynchrones et laisse les tests existants intacts  donne-moi les fichiers de test complets et un tableau test

> Depuis client/, dart analyze --fatal-infos et dart test donnent la sortie ci-dessous ; explique la cause de chaque erreur et la correction minimale, en distinguant ce qui vient de mon code et ce qui vient de l'environnement ou du dossier depuis lequel j'ai lance la commande

> mon analyse est que le vrai probleme est une regle appliquee a un seul endroit alors que trois fichiers decodent du base64 venant de l'exterieur
> liste chaque decodage base64 de client/lib/src et dis-moi lequel n'est pas protege

> je veux une seule fonction de decodage dans codec.dart a cote de hexDecode
> elle gere base64 et base64url et echoue toujours en ProtocolException
> remplace tous les decodages directs par cette fonction sans changer le format ni le comportement pour une entree valide
> donne-moi une commande grep qui prouve qu'il ne reste aucun decodage direct
> ajoute un test pour chaque appelant qui n'etait pas protege et un test pour le cas base64url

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
